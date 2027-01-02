[CmdletBinding()]
param([string]$Folder = '',[string]$Destination = '')
$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot)
if (!$Folder) { $Folder = "$root\.windows\desktop\Release" }
if (!$Destination) { $Destination = "$root\.windows\reports" }
New-Item -ItemType Directory -Force -Path $Destination | Out-Null
$env:AXIOM_DESKTOP_LOG = "$Destination\window.log"
. "$PSScriptRoot\WindowCapture.ps1"

$started = Get-Date
try {
    $process = Start-AxiomWindow "$Folder\Axiom.exe"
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
        [System.Windows.Forms.SendKeys]::SendWait('^+d')
        Start-Sleep -Milliseconds 600
        if (!(Select-String -Path $env:AXIOM_DESKTOP_LOG -Pattern "$($process.Id) Theme 2")) { throw 'Dark keyboard command failed' }
        Save-WindowImage $process.MainWindowHandle 'Dark'
        [void][AxiomScreen]::SetWindowPos($process.MainWindowHandle,[IntPtr]::Zero,42,5,690,712,4)
        Start-Sleep -Milliseconds 600
        Save-WindowImage $process.MainWindowHandle 'Narrow'
        [System.Windows.Forms.SendKeys]::SendWait('^+l')
        Start-Sleep -Milliseconds 550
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
