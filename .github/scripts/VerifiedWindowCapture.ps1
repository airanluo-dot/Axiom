# Replacement only in the temporary compatibility test directory. The MSI and
# the two original UI test scripts remain byte-for-byte unchanged.
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class AxiomScreen {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int left,top,right,bottom; }
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr handle,out RECT rect);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr handle);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr handle,out uint pid);
    [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr handle,uint flags);
    [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr handle);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr handle,IntPtr insertAfter,int x,int y,int w,int h,uint flags);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr handle,int command);
    [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
    [DllImport("dwmapi.dll")] public static extern int DwmFlush();
    [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr handle,int what,out RECT rect,int bytes);
}
'@
[void][AxiomScreen]::SetThreadDpiAwarenessContext([IntPtr](-4))
function Start-AxiomWindow([string]$Executable,[string]$Arguments='') {
    $previousPath=$env:PATH
    try {
        $env:PATH="$env:SystemRoot\System32;$env:SystemRoot"
        $parameters=@{FilePath=$Executable; WorkingDirectory=$env:TEMP; PassThru=$true}
        if ($Arguments) { $parameters.ArgumentList=$Arguments }
        return Start-Process @parameters
    } finally { $env:PATH=$previousPath }
}
function Get-WindowIdentity([IntPtr]$Handle) {
    [uint32]$owner=0
    [void][AxiomScreen]::GetWindowThreadProcessId($Handle,[ref]$owner)
    $path=$null
    if ($owner) { $path=(Get-Process -Id $owner -ErrorAction Stop).Path }
    return [ordered]@{hwnd=$Handle.ToInt64(); pid=$owner; path=$path}
}
function Assert-AxiomForeground([IntPtr]$Handle,[string]$Purpose,[bool]$Acquire=$true) {
    $expected=Get-WindowIdentity $Handle
    $program=[IO.Path]::GetFullPath((Join-Path $Folder 'Axiom.exe'))
    if (!$expected.pid -or $expected.path -ine $program) { throw 'The target HWND is not the installed Axiom executable' }
    $stop=[DateTime]::UtcNow.AddSeconds(6)
    do {
        $accepted=$false
        if ($Acquire) {
            [void][AxiomScreen]::ShowWindow($Handle,9)
            $accepted=[AxiomScreen]::SetForegroundWindow($Handle)
        }
        $foreground=[AxiomScreen]::GetForegroundWindow()
        $actual=Get-WindowIdentity $foreground
        $correct=$actual.pid -eq $expected.pid -and $actual.path -ieq $program -and
            [AxiomScreen]::GetAncestor($foreground,2) -eq [AxiomScreen]::GetAncestor($Handle,2)
        [ordered]@{at=[DateTime]::UtcNow.ToString('o'); purpose=$Purpose; setForeground=$accepted;
            target=$expected; foreground=$actual; verified=$correct} | ConvertTo-Json -Compress -Depth 5 |
            Add-Content "$Destination\foreground.ndjson" -Encoding UTF8
        if ($correct) { return $actual }
        if (!$Acquire) { break }
        Start-Sleep -Milliseconds 150
    } while ([DateTime]::UtcNow -lt $stop)
    throw "Axiom does not own the foreground before $Purpose. See foreground.ndjson; no product screenshot was accepted."
}
function Save-WindowImage([IntPtr]$Handle,[string]$Name) {
    $before=Assert-AxiomForeground $Handle ('capture '+$Name)
    [void][AxiomScreen]::DwmFlush()
    Start-Sleep -Milliseconds 900
    $before=Assert-AxiomForeground $Handle ('capture pixels '+$Name)
    $rect=New-Object AxiomScreen+RECT
    if ([AxiomScreen]::DwmGetWindowAttribute($Handle,9,[ref]$rect,16) -ne 0 -and ![AxiomScreen]::GetWindowRect($Handle,[ref]$rect)) { throw "No HWND for $Name" }
    $width=$rect.right-$rect.left; $height=$rect.bottom-$rect.top
    $bitmap=[System.Drawing.Bitmap]::new($width,$height)
    try {
        $graphics=[System.Drawing.Graphics]::FromImage($bitmap)
        try { $graphics.CopyFromScreen($rect.left,$rect.top,0,0,$bitmap.Size) } finally { $graphics.Dispose() }
        # Never reclaim focus here: that could accept pixels copied while an
        # unrelated window covered Axiom. A changed foreground rejects the image.
        $after=Assert-AxiomForeground $Handle ('accept capture '+$Name) $false
        $image=Join-Path $Destination ($Name+'.png')
        $bitmap.Save($image,[System.Drawing.Imaging.ImageFormat]::Png)
        $colors=[Collections.Generic.HashSet[int]]::new()
        for ($y=0;$y -lt $height;$y+=5) { for ($x=0;$x -lt $width;$x+=5) { [void]$colors.Add($bitmap.GetPixel($x,$y).ToArgb()) } }
        $dpi=[AxiomScreen]::GetDpiForWindow($Handle)
        "$Name $width x $height dpi=$dpi sampled colors=$($colors.Count)" | Tee-Object -Append "$Destination\screen.log"
        if ($colors.Count -lt 20) { throw "Blank desktop capture for $Name" }
        $receipt=Join-Path $Destination 'Captures.json'
        $records=@()
        if (Test-Path $receipt) { $records=@(Get-Content $receipt -Raw | ConvertFrom-Json) }
        $records+=@([ordered]@{name=$Name; image=($Name+'.png'); sha256=(Get-FileHash $image).Hash.ToLowerInvariant();
            bytes=(Get-Item $image).Length; width=$width; height=$height; dpi=$dpi;
            window=(Get-WindowIdentity $Handle); foregroundBefore=$before; foregroundAfter=$after; capturedAt=[DateTime]::UtcNow.ToString('o')})
        ConvertTo-Json -InputObject @($records) -Depth 7 | Set-Content $receipt -Encoding UTF8
        # Both keyboard sends in the original Window.ps1 immediately follow
        # this function. Verify foreground again on return before those sends.
        $null=Assert-AxiomForeground $Handle ('next original UI action after '+$Name) $false
    } finally { $bitmap.Dispose() }
}
