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
$registrations = @(
    @{path=$registry; name='InstallDir'},
    @{path='HKCU:\Software\Classes\Axiom.Workspace'; name=''},
    @{path='HKCU:\Software\Classes\Axiom.Workspace\DefaultIcon'; name=''},
    @{path=$typed; name=''},
    @{path='HKCU:\Software\Classes\.axiom\OpenWithProgids'; name='Axiom.Workspace'},
    @{path='HKCU:\Software\Classes\Applications\Axiom.exe\shell\open\command'; name=''},
    @{path='HKCU:\Software\Classes\Applications\Axiom.exe\SupportedTypes'; name='.axiom'},
    @{path='HKCU:\Software\Microsoft\Windows\CurrentVersion\App Paths\Axiom.exe'; name=''}
)
function Test-Registration($Entry) {
    if (!(Test-Path -LiteralPath $Entry.path)) { return $false }
    return (Get-Item -LiteralPath $Entry.path).GetValueNames() -contains $Entry.name
}
if ((Test-Path $installed) -or (Test-Path $shortcut) -or (Test-Path $registry) -or (Test-Path $typed)) {
    throw 'A preexisting Axiom installation was detected. No changes made.'
}
if ((Get-FileHash $package).Hash -ne $meta.sha256) { throw 'MSI digest mismatch' }
$os = Get-CimInstance Win32_OperatingSystem
$result = [ordered]@{
    platform=$os.Caption; version=$os.Version
    architecture=$env:PROCESSOR_ARCHITECTURE
    osArchitecture=[System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
    processArchitecture=[System.Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture.ToString()
    runner=$env:RUNNER_NAME; runnerImage=$env:ImageOS; runnerImageVersion=$env:ImageVersion
    payload='x64'; commit=$meta.commit; tree=$meta.tree; sha256=$meta.sha256
    installed=$false; verifiedFiles=0; launched=$false; uiPassed=$false
    macReadback=$false; macReadbackStatus='not provided'; uninstalled=$false; passed=$false
    stage='package identity'; installerOperations=@()
    offline=[ordered]@{status='not-tested'; method='per-program outbound Windows Firewall block'; rules=@(); cleanup='not needed'}
}
$offlineRuleNames=[Collections.Generic.List[string]]::new()
function Save-InstallState {
    $result | ConvertTo-Json -Depth 8 | Set-Content "$reports\installation.json" -Encoding UTF8
}
function Set-InstallStage([string]$Name) {
    $result.stage=$Name
    Save-InstallState
}
function Read-AuthenticodeState([string]$Path) {
    $signature=Get-AuthenticodeSignature -FilePath $Path
    return [ordered]@{ status=$signature.Status.ToString(); message=$signature.StatusMessage
        signerSubject=$signature.SignerCertificate.Subject; signerThumbprint=$signature.SignerCertificate.Thumbprint
        timestampSubject=$signature.TimeStamperCertificate.Subject }
}
function Enable-OfflineVerification {
    try {
        $profiles=@(Get-NetFirewallProfile -PolicyStore ActiveStore)
        $result.offline.profiles=@($profiles | Select-Object Name,Enabled,AllowLocalFirewallRules)
        $result.offline.connections=@(Get-NetConnectionProfile | Select-Object InterfaceAlias,NetworkCategory)
        $result.offline.service=(Get-Service MpsSvc).Status.ToString()
        if (!$profiles.Count -or @($profiles | Where-Object { $_.Enabled.ToString() -ne 'True' -or $_.AllowLocalFirewallRules.ToString() -eq 'False' }).Count -or
            $result.offline.service -ne 'Running') {
            throw 'Active firewall policy or service does not enforce local program rules. No system policy was changed.'
        }
        foreach ($program in @("$installed\Axiom.exe","$installed\bin\axiom.exe","$installed\bin\axiom-mcp.exe")) {
            $name='Axiom-Offline-Test-'+[Guid]::NewGuid().ToString('N')
            $offlineRuleNames.Add($name)
            $null=New-NetFirewallRule -Name $name -DisplayName $name -Program $program -Direction Outbound -Action Block -Profile Any -Enabled True
            $active=@(Get-NetFirewallRule -PolicyStore ActiveStore -Name $name)
            $filters=@($active | Get-NetFirewallApplicationFilter)
            if ($active.Count -ne 1 -or $active[0].Enabled.ToString() -ne 'True' -or $active[0].Direction.ToString() -ne 'Outbound' -or
                $active[0].Action.ToString() -ne 'Block' -or $active[0].Profile.ToString() -ne 'Any' -or
                $filters.Count -ne 1 -or $filters[0].Program -ine $program) {
                throw "The active outbound block does not match $program"
            }
            $result.offline.rules+=@([ordered]@{name=$name; program=$program; active=$true; direction='Outbound'; action='Block'; profile='Any'})
        }
        $result.offline.status='enforced'
        $result.offline.startedAt=[DateTime]::UtcNow.ToString('o')
        $result.offline.cleanup='pending'
    } catch {
        # An unavailable or centrally disabled firewall cannot establish offline
        # operation. Preserve that limitation while testing the installed app.
        $result.offline.status='not-tested'
        $result.offline.reason=$_ | Out-String
    }
    Save-InstallState
}
function Remove-OfflineVerification {
    $errors=@()
    foreach ($name in $offlineRuleNames) {
        try {
            if (Get-NetFirewallRule -Name $name -ErrorAction SilentlyContinue) {
                Remove-NetFirewallRule -Name $name
            }
            if ((Get-NetFirewallRule -Name $name -ErrorAction SilentlyContinue) -or
                (Get-NetFirewallRule -PolicyStore ActiveStore -Name $name -ErrorAction SilentlyContinue)) {
                throw "Temporary firewall rule remains: $name"
            }
        } catch { $errors+=@($_ | Out-String) }
    }
    $result.offline.cleanup=if ($errors.Count) {'failed'} elseif ($offlineRuleNames.Count) {'removed'} else {'not needed'}
    if ($errors.Count) {
        $result.offline.cleanupErrors=$errors
        throw 'Could not remove all dedicated Axiom offline test rules'
    }
}
function Invoke-WindowsInstaller([string]$Operation, [string]$Target, [string]$Name) {
    $log = "$reports\$Name.log"
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $p = Start-Process "$env:SystemRoot\system32\msiexec.exe" -ArgumentList @($Operation,('"' + $Target + '"'),'/qn','/norestart','/L*v',('"' + $log + '"')) -Wait -PassThru
    $result.installerOperations+=@([ordered]@{name=$Name; operation=$Operation; exitCode=$p.ExitCode; milliseconds=$timer.ElapsedMilliseconds; log="$Name.log"})
    Save-InstallState
    if ($p.ExitCode -ne 0) {
        Select-String -Path $log -Pattern 'Return value 3|Error [0-9]+|Product:|failed' -Context 3 | Select-Object -First 12
        throw "Windows Installer $Name returned $($p.ExitCode)"
    }
}
$failure=$null
$uninstallFailure=$null
$offlineCleanupFailure=$null
try {
    $result.msiSignature=Read-AuthenticodeState $package
    Save-InstallState
    Set-InstallStage 'install'
    Invoke-WindowsInstaller '/i' $package 'msi-install'
    $result.installed = $true
    Save-InstallState
    Set-InstallStage 'installed files and shell registration'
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
    foreach ($entry in $registrations) {
        if (!(Test-Registration $entry)) { throw "Missing shell registration $($entry.path) [$($entry.name)]" }
    }
    $result.desktopSignature=Read-AuthenticodeState "$installed\Axiom.exe"
    Save-InstallState
    New-Item -ItemType Directory -Path "$reports\installed" -Force | Out-Null
    $env:PYTHONUTF8 = '1'
    Set-InstallStage 'offline program isolation'
    Enable-OfflineVerification
    Set-InstallStage 'CLI and MCP'
    python.exe -u Windows/Tests/engine.py --bin "$installed\bin" --out "$reports\installed" 2>&1 | Tee-Object "$reports\installed\check.log"
    if ($LASTEXITCODE) { throw 'Installed CLI or MCP verification failed' }
    Set-InstallStage 'studio'
    python.exe -u Windows/Tests/studio.py --bin "$installed\bin" --out "$reports\installed" 2>&1 | Tee-Object "$reports\installed\studio.log"
    if ($LASTEXITCODE) { throw 'Installed studio verification failed' }
    Set-InstallStage 'PNG and PDF export'
    python.exe -u Windows/Tests/export.py --bin "$installed\bin" --out "$reports\installed\exports" 2>&1 | Tee-Object "$reports\installed\exports.log"
    if ($LASTEXITCODE) { throw 'Installed native PDF or PNG export failed' }
    Set-InstallStage 'original review transport diagnosis'
    python.exe -u Windows/Tests/recognition.py --bin "$installed\bin" --out "$reports\installed\diagnostic-vision" --diagnose-review 2>&1 | Tee-Object "$reports\installed\diagnostic-review.log"
    $result.reviewDiagnosticExitCode=$LASTEXITCODE
    Save-InstallState
    # The old transport probe is evidence, not a replacement for the mandatory
    # installed recognition/review below. Keep running that independent check.
    Set-InstallStage 'formula recognition and review'
    python.exe -u Windows/Tests/recognition.py --bin "$installed\bin" --out "$reports\installed\vision" --installed 2>&1 | Tee-Object "$reports\installed\recognition.log"
    if ($LASTEXITCODE) { throw 'Installed formula recognition failed' }
    Set-InstallStage 'installed window'
    & "$PSScriptRoot\Window.ps1" -Folder $installed -Destination "$reports\installed"
    $result.launched = $true
    Set-InstallStage 'installed UI interaction'
    & powershell.exe -NoProfile -STA -File "$PSScriptRoot\Interaction.ps1" -Folder $installed -Destination "$reports\installed\ui" -ReviewedDocument "$reports\installed\Interop\InkEdited.axiom" *> "$reports\installed\ui.log"
    if ($LASTEXITCODE) { throw 'Interactive UI Automation tests failed' }
    $result.uiPassed = $true
    if (Test-Path "$root\.windows\mac-return\Readback.json") {
        $peer=Get-Content "$root\.windows\mac-return\Readback.json" -Raw | ConvertFrom-Json
        if (!$peer.passed) { throw 'The Mac peer did not complete its readback' }
        $result.macReadbackStatus='running'
        Set-InstallStage 'Mac document return'
        python.exe Windows/Tests/interop.py --bin "$installed\bin" --input "$root\.windows\mac-return" --output "$reports\installed\windows-return" --build $meta.version.build *> "$reports\installed\exchange.log"
        if ($LASTEXITCODE) { throw 'Reopening the edited Mac documents failed' }
        $result.macReadback = $true
        $result.macReadbackStatus='passed'
    }
    Set-InstallStage 'functional checks complete'
    Save-InstallState
} catch {
    $failure=$_
    $result.failedStage=$result.stage
    $result.error=$_ | Out-String
    $_ | Out-String | Set-Content "$reports\installation-error.txt"
} finally {
    if ($result.offline.status -eq 'enforced') {
        $result.offline.checksPassed=!$failure
        $result.offline.finishedAt=[DateTime]::UtcNow.ToString('o')
    }
    try { Remove-OfflineVerification } catch { $offlineCleanupFailure=$_ }
    try {
        if ($result.installed) {
            Set-InstallStage 'uninstall'
            # These are actual documents saved by the installed program, outside
            # its program folder. Keep their hashes across Windows Installer removal.
            $documents=@(Get-ChildItem "$reports\installed" -Filter '*.axiom' -Recurse -File -ErrorAction SilentlyContinue |
                ForEach-Object { [ordered]@{path=$_.FullName; sha256=(Get-FileHash -LiteralPath $_.FullName).Hash} })
            Invoke-WindowsInstaller '/x' $meta.productCode 'msi-uninstall'
            $result.remainingFiles=@($meta.files | Where-Object { Test-Path -LiteralPath (Join-Path $installed $_.path) } | ForEach-Object { $_.path })
            $result.remainingRegistrations=@($registrations | Where-Object { Test-Registration $_ } | ForEach-Object { "$($_.path) [$($_.name)]" })
            if ($result.remainingFiles.Count -or (Test-Path $shortcut) -or $result.remainingRegistrations.Count) {
                throw 'Uninstaller left program files or shell registration behind'
            }
            $result.uninstalled = $true
            foreach ($document in $documents) {
                if (!(Test-Path -LiteralPath $document.path) -or (Get-FileHash -LiteralPath $document.path).Hash -ne $document.sha256) {
                    throw "Uninstall changed a saved workspace: $($document.path)"
                }
            }
            $result.preservedDocuments=$documents
            $result.documentsPreserved=$documents.Count -gt 0
        }
    } catch {
        $uninstallFailure=$_
        $result.uninstallError=$_ | Out-String
        $_ | Out-String | Set-Content "$reports\uninstallation-error.txt"
    } finally {
        $result.passed=(!$failure -and !$uninstallFailure -and !$offlineCleanupFailure -and $result.uninstalled)
        $result.stage='complete'
        Save-InstallState
    }
}
if ($failure) { throw $failure }
if ($uninstallFailure) { throw $uninstallFailure }
if ($offlineCleanupFailure) { throw $offlineCleanupFailure }
