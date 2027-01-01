[CmdletBinding()]
param([string]$Folder = '',[string]$Destination = '')
$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot)
if (!$Folder) { $Folder = "$root\.windows\desktop\Release" }
if (!$Destination) { $Destination = "$root\.windows\reports" }
$env:AXIOM_DESKTOP_LOG = "$Destination\window.log"
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class AxiomScreen {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int left,top,right,bottom; }
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr handle,out RECT rect);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr handle);
    [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr handle);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr handle,IntPtr insertAfter,int x,int y,int w,int h,uint flags);
    [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
    [DllImport("dwmapi.dll")] public static extern int DwmFlush();
    [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr handle,int what,out RECT rect,int bytes);
}
'@
[void][AxiomScreen]::SetThreadDpiAwarenessContext([IntPtr](-4))
function Save-WindowImage([IntPtr]$Handle,[string]$Name) {
    [void][AxiomScreen]::SetForegroundWindow($Handle)
    [void][AxiomScreen]::DwmFlush()
    Start-Sleep -Milliseconds 900
    $rect = New-Object AxiomScreen+RECT
    if ([AxiomScreen]::DwmGetWindowAttribute($Handle,9,[ref]$rect,16) -ne 0 -and ![AxiomScreen]::GetWindowRect($Handle,[ref]$rect)) { throw "No HWND for $Name" }
    $width = $rect.right-$rect.left
    $height = $rect.bottom-$rect.top
    $bitmap = [System.Drawing.Bitmap]::new($width,$height)
    try {
        $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
        try {
            $graphics.CopyFromScreen($rect.left,$rect.top,0,0,$bitmap.Size)
        } finally { $graphics.Dispose() }
        $bitmap.Save("$Destination\$Name.png",[System.Drawing.Imaging.ImageFormat]::Png)
        $colors = [Collections.Generic.HashSet[int]]::new()
        for ($y=0; $y -lt $height; $y+=5) {
            for ($x=0; $x -lt $width; $x+=5) { [void]$colors.Add($bitmap.GetPixel($x,$y).ToArgb()) }
        }
        "$Name $width x $height dpi=$([AxiomScreen]::GetDpiForWindow($Handle)) sampled colors=$($colors.Count)" | Tee-Object -Append "$Destination\screen.log"
        if ($colors.Count -lt 20) { throw "Blank desktop capture for $Name" }
    } finally { $bitmap.Dispose() }
}

$started = Get-Date
try {
    $process = Start-Process -FilePath "$Folder\Axiom.exe" -PassThru -WorkingDirectory $env:TEMP
    $ready = $false
    for($n=0;$n -lt 90;$n++) {
        Start-Sleep -Milliseconds 500
        $process.Refresh()
        if ($process.HasExited) { throw "Desktop exited $($process.ExitCode)" }
        if ((Test-Path $env:AXIOM_DESKTOP_LOG) -and (Select-String -Path $env:AXIOM_DESKTOP_LOG -Pattern "$($process.Id) Workspace ready")) {
            $ready = $true
            break
        }
    }
    $process.Refresh()
    if ($process.MainWindowHandle) { Save-WindowImage $process.MainWindowHandle 'Intersections' }
    if (!$ready -or !$process.MainWindowHandle) { throw 'No ready Axiom desktop window' }
    if ($Destination.EndsWith('installed')) {
        [System.Windows.Forms.SendKeys]::SendWait('^%d')
        Start-Sleep -Milliseconds 600
        if (!(Select-String -Path $env:AXIOM_DESKTOP_LOG -Pattern "$($process.Id) Theme 2")) { throw 'Dark keyboard command failed' }
        Save-WindowImage $process.MainWindowHandle 'Dark'
        [void][AxiomScreen]::SetWindowPos($process.MainWindowHandle,[IntPtr]::Zero,42,5,690,712,4)
        Start-Sleep -Milliseconds 600
        Save-WindowImage $process.MainWindowHandle 'Narrow'
    }
    if (!$process.CloseMainWindow() -or !$process.WaitForExit(12000)) {
        Save-WindowImage $process.MainWindowHandle 'CloseFailure'
        throw 'Window failed to close'
    }
    if ($process.ExitCode -ne 0) { throw "Desktop exited $($process.ExitCode)" }
} catch {
    $_ | Out-String | Set-Content "$Destination\window-error.txt"
    Get-WinEvent -FilterHashtable @{LogName='Application';StartTime=$started} -ErrorAction SilentlyContinue |
        Where-Object { $_.Message -match 'Axiom\.exe|Axiom\.dll|Microsoft\.UI\.Xaml' } |
        Select-Object TimeCreated,Id,Message | Format-List | Out-File "$Destination\application-events.txt"
    throw
} finally {
    if ($process -and !$process.HasExited) { $process.Kill() }
}
