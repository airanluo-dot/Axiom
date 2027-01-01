# Intentionally limited to the disposable GitHub-hosted Windows test machine.
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted') {
    throw 'Use a fresh hosted Windows job for the installation lifecycle test.'
}
$root = Split-Path (Split-Path $PSScriptRoot)
$reports = "$root\.windows\reports"
$meta = Get-Content "$reports\installer.json" -Raw | ConvertFrom-Json
$package = "$root\.windows\distribution\$($meta.name)"
$installed = "$env:LOCALAPPDATA\Programs\Axiom"
$shortcut = [Environment]::GetFolderPath('Programs') + '\Axiom.lnk'
$registry = 'HKCU:\Software\Axiom\Windows'
$typed = 'HKCU:\Software\Classes\Axiom.Workspace\shell\open\command'
if ((Test-Path $installed) -or (Test-Path $shortcut) -or (Test-Path $registry) -or (Test-Path $typed)) {
    throw 'A preexisting Axiom installation was detected. No changes made.'
}
if ((Get-FileHash $package).Hash -ne $meta.sha256) { throw 'MSI digest mismatch' }
$os = Get-CimInstance Win32_OperatingSystem
$result = [ordered]@{ platform=$os.Caption; version=$os.Version; architecture=$env:PROCESSOR_ARCHITECTURE; payload='x64'; commit=$meta.commit; sha256=$meta.sha256; installed=$false; verifiedFiles=0; launched=$false; uninstalled=$false }
function Save-InstallState {
    $result | ConvertTo-Json -Depth 4 | Set-Content "$reports\installation.json"
}
function Invoke-WindowsInstaller([string]$Operation, [string]$Target, [string]$Name) {
    $log = "$reports\$Name.log"
    $p = Start-Process "$env:SystemRoot\system32\msiexec.exe" -ArgumentList @($Operation,('"' + $Target + '"'),'/qn','/norestart','/L*v',('"' + $log + '"')) -Wait -PassThru
    if ($p.ExitCode -ne 0) {
        Select-String -Path $log -Pattern 'Return value 3|Error [0-9]+|Product:|failed' -Context 3 | Select-Object -First 12
        throw "Windows Installer $Name returned $($p.ExitCode)"
    }
}
try {
    Save-InstallState
    Invoke-WindowsInstaller '/i' $package 'msi-install'
    $result.installed = $true
    Save-InstallState
    if (!(Test-Path $shortcut)) { throw 'Missing Start menu shortcut' }
    $link = (New-Object -ComObject WScript.Shell).CreateShortcut($shortcut)
    $result.shortcut = $link.TargetPath
    if ($link.TargetPath -ne "$installed\Axiom.exe") { throw 'Unexpected shortcut target' }
    $result.command = (Get-Item $typed).GetValue('')
    if ($result.command -ne ('"' + $installed + '\Axiom.exe" "%1"')) { throw 'Wrong workspace file association' }
    foreach ($item in $meta.files) {
        $path = Join-Path $installed $item.path
        if (!(Test-Path -LiteralPath $path) -or (Get-FileHash -LiteralPath $path).Hash -ne $item.sha256) { throw "Changed or missing file $($item.path)" }
        $result.verifiedFiles += 1
    }
    Save-InstallState
    New-Item -ItemType Directory -Path "$reports\installed" -Force | Out-Null
    $env:PYTHONUTF8 = '1'
    python.exe -u Windows/Tests/engine.py --bin "$installed\bin" --out "$reports\installed" 2>&1 | Tee-Object "$reports\installed\check.log"
    if ($LASTEXITCODE) { throw 'Installed CLI or MCP verification failed' }
    python.exe -u Windows/Tests/studio.py --bin "$installed\bin" --out "$reports\installed" 2>&1 | Tee-Object "$reports\installed\studio.log"
    if ($LASTEXITCODE) { throw 'Installed studio verification failed' }
    python.exe -u Windows/Tests/export.py --bin "$installed\bin" --out "$reports\installed\exports" 2>&1 | Tee-Object "$reports\installed\exports.log"
    if ($LASTEXITCODE) { throw 'Installed native PDF or PNG export failed' }
    python.exe -u Windows/Tests/recognition.py --bin "$installed\bin" --out "$reports\installed\vision" --installed 2>&1 | Tee-Object "$reports\installed\recognition.log"
    if ($LASTEXITCODE) { throw 'Installed formula recognition failed' }
    & "$PSScriptRoot\Window.ps1" -Folder $installed -Destination "$reports\installed"
    & powershell.exe -NoProfile -STA -File "$PSScriptRoot\Interaction.ps1" -Folder $installed -Destination "$reports\installed\ui" *> "$reports\installed\ui.log"
    if ($LASTEXITCODE) { throw 'Interactive UI Automation tests failed' }
    if (Test-Path "$root\.windows\mac-return\Readback.json") {
        python.exe Windows/Tests/interop.py --bin "$installed\bin" --input "$root\.windows\mac-return" --output "$reports\installed\windows-return" --build $meta.version.build *> "$reports\installed\exchange.log"
        if ($LASTEXITCODE) { throw 'Reopening the edited Mac documents failed' }
        $result.macReadback = $true
    }
    $result.launched = $true
    Save-InstallState
} catch {
    $_ | Out-String | Set-Content "$reports\installation-error.txt"
    throw
} finally {
    if ($result.installed) {
        Invoke-WindowsInstaller '/x' $meta.productCode 'msi-uninstall'
        if ((Test-Path "$installed\Axiom.exe") -or (Test-Path $shortcut) -or (Test-Path $typed)) {
            throw 'Uninstaller left a program or shell registration behind'
        }
        $result.uninstalled = $true
    }
    Save-InstallState
}
