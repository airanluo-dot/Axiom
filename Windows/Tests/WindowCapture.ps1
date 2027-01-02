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
function Start-AxiomWindow([string]$Executable,[string]$Arguments='') {
    # Inherit a normal OS-only PATH. The installed window and its child engine
    # must locate their runtime in their own payload, not the build toolchain.
    $previousPath=$env:PATH
    try {
        $env:PATH="$env:SystemRoot\System32;$env:SystemRoot"
        $parameters=@{FilePath=$Executable; WorkingDirectory=$env:TEMP; PassThru=$true}
        if ($Arguments) { $parameters.ArgumentList=$Arguments }
        return Start-Process @parameters
    } finally { $env:PATH=$previousPath }
}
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
