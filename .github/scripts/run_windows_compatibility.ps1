# Reuse the already tested Build 85 MSI. This script never builds product code.
param([Parameter(Mandatory)][ValidateSet('x64-return','arm-ui-return')][string]$Mode)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$false
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted') {
    throw 'Compatibility installation is limited to disposable GitHub-hosted runners'
}
$root=Split-Path (Split-Path $PSScriptRoot)
$work=Join-Path $root '.compat'
$reports=Join-Path $work 'reports'
New-Item -ItemType Directory -Force -Path $reports | Out-Null
$testedCommit='10c6e06f08e0a13b44e702c32a72dfeb7b549093'
$testedTree='6fbb1cb2efbc8173f79afe0e4de8898d651a2825'
$expectedSHA='768ef21278a80015aa8ae0ad68ecbdea12eb70043b9cb55df68096da7694a140'
$os=Get-CimInstance Win32_OperatingSystem
$result=[ordered]@{
    schemaVersion=1; mode=$Mode; sourceRunId=53272392420
    testedCommit=$testedCommit; testedTree=$testedTree
    controlCommit=(git -C $root rev-parse HEAD).Trim(); controlTree=(git -C $root rev-parse 'HEAD^{tree}').Trim()
    environment=[ordered]@{platform=$os.Caption; version=$os.Version
        osArchitecture=[System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
        processArchitecture=[System.Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture.ToString()
        runner=$env:RUNNER_NAME; image=$env:ImageOS; imageVersion=$env:ImageVersion}
    payload='x64'; installed=$false; verifiedFiles=0; installedBinaries=[ordered]@{}
    windowPassed=$null; uiPassed=$null; readbackPassed=$false; uninstalled=$false
    documentsPreserved=$false; passed=$false; stage='inputs'; installerOperations=@(); commands=@()
    scope=if ($Mode -eq 'x64-return') {'Mac Build 79 return only; prior x64 math, recognition and UI results are not rerun'}
        else {'Unresolved Windows 11 Arm UI and Mac return only; prior Arm math and recognition results are not rerun'}
}
$installed=Join-Path $env:LOCALAPPDATA 'Programs\Axiom'
$shortcut=[Environment]::GetFolderPath('Programs')+'\Axiom.lnk'
$registrations=@(
    @{path='HKCU:\Software\Axiom\Windows'; name='InstallDir'},
    @{path='HKCU:\Software\Classes\Axiom.Workspace'; name=''},
    @{path='HKCU:\Software\Classes\Axiom.Workspace\DefaultIcon'; name=''},
    @{path='HKCU:\Software\Classes\Axiom.Workspace\shell\open\command'; name=''},
    @{path='HKCU:\Software\Classes\.axiom\OpenWithProgids'; name='Axiom.Workspace'},
    @{path='HKCU:\Software\Classes\Applications\Axiom.exe\shell\open\command'; name=''},
    @{path='HKCU:\Software\Classes\Applications\Axiom.exe\SupportedTypes'; name='.axiom'},
    @{path='HKCU:\Software\Microsoft\Windows\CurrentVersion\App Paths\Axiom.exe'; name=''}
)
function Save-State { $result | ConvertTo-Json -Depth 14 | Set-Content "$reports\Compatibility.json" -Encoding UTF8 }
function Stage([string]$Name) { $result.stage=$Name; Save-State; Write-Host $Name }
function Test-Registration($Entry) {
    return (Test-Path -LiteralPath $Entry.path) -and ((Get-Item -LiteralPath $Entry.path).GetValueNames() -contains $Entry.name)
}
function Read-Signature([string]$Path) {
    $signature=Get-AuthenticodeSignature -FilePath $Path
    return [ordered]@{status=$signature.Status.ToString(); message=$signature.StatusMessage
        signerSubject=$signature.SignerCertificate.Subject; signerThumbprint=$signature.SignerCertificate.Thumbprint
        timestampSubject=$signature.TimeStamperCertificate.Subject}
}
function Invoke-Check([string]$Executable,[string[]]$Arguments,[string]$Name,[int]$Seconds=480) {
    $info=[Diagnostics.ProcessStartInfo]::new()
    $info.FileName=$Executable; $info.WorkingDirectory=$root; $info.UseShellExecute=$false
    $info.RedirectStandardOutput=$true; $info.RedirectStandardError=$true
    foreach ($argument in $Arguments) { $info.ArgumentList.Add($argument) }
    $process=[Diagnostics.Process]::new(); $process.StartInfo=$info
    $record=[ordered]@{name=$Name; executable=$Executable; arguments=$Arguments; timeoutSeconds=$Seconds
        stdout=($Name+'.stdout.log'); stderr=($Name+'.stderr.log'); startedAt=[DateTime]::UtcNow.ToString('o')}
    $outStream=[IO.File]::Create((Join-Path $reports $record.stdout))
    $errStream=[IO.File]::Create((Join-Path $reports $record.stderr))
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $started=$false; $commandFailure=$null; $cleanupErrors=@(); $outTask=$null; $errTask=$null
    try {
        if (!$process.Start()) { throw "Cannot start $Name" }
        $started=$true
        $outTask=$process.StandardOutput.BaseStream.CopyToAsync($outStream)
        $errTask=$process.StandardError.BaseStream.CopyToAsync($errStream)
        $exited=$process.WaitForExit($Seconds*1000)
        if (!$exited) { $record.timedOut=$true; throw "$Name exceeded its bounded execution time; see raw stdout/stderr" }
        $record.exitCode=$process.ExitCode
        if (![Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($outTask,$errTask),10000)) {
            $record.outputDrainTimeout=$true; throw "$Name exited but stdout/stderr did not close within ten seconds"
        }
        if ($process.ExitCode -ne 0) { throw "$Name exited $($process.ExitCode); see raw stdout/stderr" }
    } catch { $commandFailure=$_; $record.error=$_ | Out-String }
    finally {
        if ($started) {
            try {
                if (!$process.HasExited) {
                    $process.Kill($true)
                    if (!$process.WaitForExit(10000)) { throw 'Process tree did not stop within ten seconds' }
                }
                $record.exitCode=$process.ExitCode
            } catch { $cleanupErrors+=@($_ | Out-String) }
            # Closing the streams prevents descendant-held pipe handles from
            # making cleanup wait indefinitely and blocking the outer uninstall.
            try { $process.StandardOutput.BaseStream.Close(); $process.StandardError.BaseStream.Close() }
            catch { $cleanupErrors+=@($_ | Out-String) }
            if ($outTask -and $errTask) {
                try {
                    if (![Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($outTask,$errTask),2000)) {
                        throw 'Output readers did not stop after their streams were closed'
                    }
                } catch { $cleanupErrors+=@($_ | Out-String) }
            }
        }
        $record.milliseconds=$timer.ElapsedMilliseconds
        $outStream.Dispose(); $errStream.Dispose(); $process.Dispose()
        if ($cleanupErrors.Count) { $record.cleanupErrors=$cleanupErrors }
        $result.commands+=@($record); Save-State
    }
    if ($commandFailure) { throw $commandFailure }
    if ($cleanupErrors.Count) { throw "$Name completed with process/output cleanup failures" }
}
function Invoke-Installer([string]$Operation,[string]$Target,[string]$Name) {
    try {
        Invoke-Check "$env:SystemRoot\System32\msiexec.exe" @($Operation,$Target,'/qn','/norestart','/L*v',"$reports\$Name.log") $Name 180
    } finally {
        $command=$result.commands[-1]
        $result.installerOperations+=@([ordered]@{name=$Name; operation=$Operation; exitCode=$command.exitCode
            milliseconds=$command.milliseconds; log=($Name+'.log'); timedOut=($command.timedOut -eq $true)})
        Save-State
    }
}
function Copy-MacReturn {
    $incoming=Join-Path $work 'from-mac'
    $destination=Join-Path $reports 'mac-return'
    New-Item -ItemType Directory -Force -Path $destination | Out-Null
    Copy-Item -Path "$incoming\*" -Destination $destination -Recurse -Force
    $peer=Get-Content "$destination\Readback.json" -Raw -Encoding UTF8 | ConvertFrom-Json
    if (!$peer.passed -or $peer.version.build -ne '79' -or @($peer.documents).Count -ne 10 -or
        @(Get-ChildItem $destination -File -Filter '*.axiom').Count -ne 10) {
        throw 'The original Mac Build 79 artifact did not contain ten completed real document returns'
    }
    foreach ($document in $peer.documents) {
        if ([IO.Path]::GetFileName($document.name) -cne $document.name -or
            (Get-FileHash -LiteralPath (Join-Path $destination $document.name)).Hash -ine $document.output) {
            throw 'Mac return bytes do not match their original readback receipt'
        }
    }
    $result.macSource=[ordered]@{runId=53272392420; artifact=('Axiom-win-mac79-'+$testedCommit)
        readbackSHA256=(Get-FileHash "$destination\Readback.json").Hash.ToLowerInvariant(); documents=10}
}
$failure=$null; $uninstallFailure=$null; $installAttempted=$false
try {
    Save-State
    if ($Mode -eq 'x64-return' -and $result.environment.osArchitecture -ne 'X64') { throw 'The x64 return job requires a native x64 Windows host' }
    if ($Mode -eq 'arm-ui-return' -and ($result.environment.osArchitecture -ne 'Arm64' -or $os.Caption -notmatch 'Windows 11')) {
        throw 'The Arm compatibility job requires an actual Windows 11 Arm64 host'
    }
    $python=(Get-Command python.exe -ErrorAction Stop).Source
    $env:PYTHONUTF8='1'
    Invoke-Check $python @('-u',"$PSScriptRoot\prepare_windows_compatibility.py") 'prepare-sources' 120
    $metadata=Join-Path $work 'from-package\reports\installer.json'
    Copy-Item -LiteralPath $metadata -Destination "$reports\installer.json"
    $meta=Get-Content $metadata -Raw -Encoding UTF8 | ConvertFrom-Json
    $package=Join-Path $work ('from-package\distribution\'+$meta.name)
    if ($meta.commit -cne $testedCommit -or $meta.tree -cne $testedTree -or $meta.sha256 -cne $expectedSHA -or
        $meta.version.build -ne 85 -or $meta.name -cne 'Axiom-0.1.0-beta.1-Windows-x64-85.msi' -or @($meta.files).Count -ne 426) {
        throw 'The downloaded installer metadata does not identify the already tested Build 85 MSI'
    }
    if ((Get-Item -LiteralPath $package).Length -ne $meta.fileSize -or (Get-FileHash -LiteralPath $package).Hash -ine $expectedSHA) {
        throw 'The downloaded MSI differs from the already tested installer'
    }
    $result.msi=[ordered]@{name=$meta.name; sha256=$expectedSHA; bytes=(Get-Item -LiteralPath $package).Length}
    $result.msiSignature=Read-Signature $package
    Copy-MacReturn
    if ($Mode -eq 'arm-ui-return') {
        $result.windowPassed=$false; $result.uiPassed=$false
        $recognition=Get-Content "$work\from-x64\installed\vision\Recognition.json" -Raw -Encoding UTF8 | ConvertFrom-Json
        $seed=Join-Path $work 'from-x64\installed\Interop\InkEdited.axiom'
        if (!$recognition.passed -or $recognition.commit -cne $testedCommit -or !$recognition.review.reopenedExact -or
            !$recognition.review.originalStrokesPreserved -or !$recognition.review.correctionPreserved -or
            (Get-FileHash -LiteralPath $seed).Hash -ine $recognition.review.documentSHA256) {
            throw 'The original x64 handwriting document is not bound to its passed recognition receipt'
        }
        New-Item -ItemType Directory -Force -Path "$reports\seed" | Out-Null
        Copy-Item -LiteralPath $seed -Destination "$reports\seed\InkEdited.axiom"
        Copy-Item -LiteralPath "$work\from-x64\installed\vision\Recognition.json" -Destination "$reports\seed\Recognition.json"
        $result.reviewedDocument=[ordered]@{path='seed/InkEdited.axiom'; sourceRunId=53272392420
            sourceArtifact=('Axiom-win-engine-'+$testedCommit); sha256=$recognition.review.documentSHA256}
        Stage 'initialize recognized hosted Arm privacy page'
        Invoke-Check "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" @(
            '-NoProfile','-STA','-File',"$PSScriptRoot\InitializeHostedArmDesktop.ps1",'-Destination',"$reports\desktop-setup") 'desktop-setup' 120
        $setup=Get-Content "$reports\desktop-setup\DesktopSetup.json" -Raw -Encoding UTF8 | ConvertFrom-Json
        if (!$setup.passed) { throw 'The hosted Arm desktop initialization did not complete' }
        $result.desktopSetupPassed=$true
    }
    if ((Test-Path -LiteralPath $installed) -or (Test-Path -LiteralPath $shortcut) -or @($registrations | Where-Object { Test-Registration $_ }).Count) {
        throw 'A preexisting Axiom installation was detected; no installation or removal is authorized'
    }
    Stage 'install the original MSI'
    $installAttempted=$true
    Invoke-Installer '/i' $package 'msi-install'
    $result.installed=$true
    Stage 'verify installed payload and shell registration'
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($item in $meta.files) {
        $path=[IO.Path]::GetFullPath((Join-Path $installed $item.path))
        if (!$path.StartsWith($installed+'\',[StringComparison]::OrdinalIgnoreCase) -or !$seen.Add($path) -or
            !(Test-Path -LiteralPath $path) -or (Get-Item -LiteralPath $path).Length -ne $item.size -or
            (Get-FileHash -LiteralPath $path).Hash -ine $item.sha256) { throw "Changed, duplicate or missing installed file $($item.path)" }
        $result.verifiedFiles++
    }
    foreach ($relative in @('Axiom.exe','bin/axiom.exe','bin/axiom-mcp.exe')) {
        $path=Join-Path $installed $relative
        $result.installedBinaries[$relative]=[ordered]@{path=$path; bytes=(Get-Item -LiteralPath $path).Length
            sha256=(Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant()}
    }
    if (!(Test-Path -LiteralPath $shortcut)) { throw 'Installed Start menu shortcut is missing' }
    $link=(New-Object -ComObject WScript.Shell).CreateShortcut($shortcut)
    if ($link.TargetPath -ine "$installed\Axiom.exe") { throw 'Unexpected Start menu shortcut target' }
    foreach ($entry in $registrations) { if (!(Test-Registration $entry)) { throw "Missing installed shell value $($entry.path) [$($entry.name)]" } }
    if ((Get-Item -LiteralPath $registrations[3].path).GetValue('') -cne ('"'+$installed+'\Axiom.exe" "%1"')) { throw 'Installed workspace open command changed' }
    $result.desktopSignature=Read-Signature "$installed\Axiom.exe"
    Save-State
    if ($Mode -eq 'arm-ui-return') {
        New-Item -ItemType Directory -Force -Path "$reports\installed\Interop" | Out-Null
        $shell="$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
        Stage 'original installed window verification with foreground-verified captures'
        Invoke-Check $shell @('-NoProfile','-STA','-File',"$work\tested\Windows\Tests\Window.ps1",'-Folder',$installed,
            '-Destination',"$reports\installed") 'window' 240
        $result.windowPassed=$true
        Stage 'original installed UI automation and actual handwriting reopen'
        Invoke-Check $shell @('-NoProfile','-STA','-File',"$work\tested\Windows\Tests\Interaction.ps1",'-Folder',$installed,
            '-Destination',"$reports\installed\ui",'-ReviewedDocument',"$reports\seed\InkEdited.axiom") 'ui' 480
        $ui=Get-Content "$reports\installed\ui\UI.json" -Raw -Encoding UTF8 | ConvertFrom-Json
        if (!$ui.passed -or @($ui.issues).Count) { throw 'Original UI test did not produce a passed receipt' }
        $result.uiPassed=$true
    }
    Stage 'read and edit all ten original Mac Build 79 returned documents'
    Invoke-Check $python @('-u',"$work\tested\Windows\Tests\interop.py",'--bin',"$installed\bin",'--input',"$reports\mac-return",
        '--output',"$reports\windows-return",'--build','85') 'mac-readback' 480
    $readback=Get-Content "$reports\windows-return\Readback.json" -Raw -Encoding UTF8 | ConvertFrom-Json
    if (!$readback.passed -or @($readback.documents).Count -ne 10 -or $readback.version.build -ne '85') { throw 'The Windows Mac-return receipt is incomplete' }
    foreach ($document in $readback.documents) {
        if ((Get-FileHash -LiteralPath (Join-Path "$reports\windows-return" $document.name)).Hash -ine $document.output -or
            (Get-FileHash -LiteralPath (Join-Path "$reports\mac-return" $document.name)).Hash -ine $document.input) {
            throw 'The actual Windows return document hashes differ from their readback receipt'
        }
    }
    $result.readbackPassed=$true
    Stage 'requested compatibility checks complete'
} catch {
    $failure=$_; $result.failedStage=$result.stage; $result.firstError=$_ | Out-String
    $_ | Out-String | Set-Content "$reports\compatibility-error.txt" -Encoding UTF8
} finally {
    try {
        if ($installAttempted) {
            Stage 'uninstall the tested MSI and preserve saved documents'
            $documents=@(Get-ChildItem -LiteralPath $reports -File -Recurse -Filter '*.axiom' | ForEach-Object {
                [ordered]@{path=[IO.Path]::GetRelativePath($reports,$_.FullName).Replace('\','/'); sha256=(Get-FileHash -LiteralPath $_.FullName).Hash.ToLowerInvariant()}
            })
            Invoke-Installer '/x' $meta.productCode 'msi-uninstall'
            $result.remainingFiles=@($meta.files | Where-Object { Test-Path -LiteralPath (Join-Path $installed $_.path) } | ForEach-Object { $_.path })
            $result.remainingRegistrations=@($registrations | Where-Object { Test-Registration $_ } | ForEach-Object { "$($_.path) [$($_.name)]" })
            if ($result.remainingFiles.Count -or (Test-Path -LiteralPath $shortcut) -or $result.remainingRegistrations.Count) {
                throw 'Uninstaller left installed program files or owned shell registration'
            }
            $result.uninstalled=$true
            foreach ($document in $documents) {
                $path=Join-Path $reports $document.path
                if (!(Test-Path -LiteralPath $path) -or (Get-FileHash -LiteralPath $path).Hash -ine $document.sha256) { throw "Uninstall changed saved document $($document.path)" }
            }
            $result.preservedDocuments=$documents
            $result.documentsPreserved=$documents.Count -gt 0
        }
    } catch {
        $uninstallFailure=$_; $result.uninstallError=$_ | Out-String
        $_ | Out-String | Set-Content "$reports\uninstallation-error.txt" -Encoding UTF8
    } finally {
        $uiComplete=$Mode -eq 'x64-return' -or ($result.windowPassed -and $result.uiPassed)
        $result.passed=(!$failure -and !$uninstallFailure -and $result.installed -and $result.verifiedFiles -eq 426 -and
            $uiComplete -and $result.readbackPassed -and $result.uninstalled -and $result.documentsPreserved)
        $result.stage='complete'; $result.finishedAt=[DateTime]::UtcNow.ToString('o'); Save-State
    }
}
if ($failure) { throw $failure }
if ($uninstallFailure) { throw $uninstallFailure }
if (!$result.passed) { throw 'Compatibility verification did not complete' }
