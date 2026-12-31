$ErrorActionPreference = 'Stop'
$Repo = Split-Path (Split-Path $PSScriptRoot)
$DataDir = Join-Path $Repo '.windows'
$Reports = Join-Path $DataDir 'reports'
$Downloads = Join-Path $DataDir 'downloads'
foreach ($p in @($DataDir, $Downloads, $Reports)) {
    New-Item -ItemType Directory -Force -Path $p | Out-Null
}
$VsWhere = Join-Path ([Environment]::GetFolderPath('ProgramFilesX86')) 'Microsoft Visual Studio\Installer\vswhere.exe'
$VSRoot = (& $VsWhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath | Select-Object -First 1)
if (!$VSRoot) { throw 'Install Visual Studio Desktop development with C++ and a Windows SDK.' }
$dev = Join-Path $VSRoot 'Common7\Tools\VsDevCmd.bat'
$lines = & cmd.exe /d /s /c "call ""$dev"" -no_logo -arch=amd64 -host_arch=amd64 >nul && set"
if ($LASTEXITCODE) { throw 'Could not initialize the MSVC x64 environment' }
foreach ($l in $lines) {
    if ($l -match '^([^=]+)=(.*)$') { [Environment]::SetEnvironmentVariable($Matches[1],$Matches[2],'Process') }
}
$NativeLock = Get-Content -LiteralPath "$PSScriptRoot\Native.lock.json" -Raw | ConvertFrom-Json
function Get-VerifiedFile([string]$Url,[string]$File,[string]$Digest) {
    if (!(Test-Path -LiteralPath $File) -or (Get-FileHash -LiteralPath $File).Hash -ne $Digest) {
        & curl.exe -fLsS --retry 3 -o "$File.part" $Url
        if ($LASTEXITCODE -or (Get-FileHash -LiteralPath "$File.part" -Algorithm SHA256).Hash -ne $Digest) {
            throw "Digest or transfer failure for $Url"
        }
        Move-Item -LiteralPath "$File.part" -Destination $File -Force
    }
}
function Start-VerifiedSwift {
    $version = $NativeLock.swift.version
    $installer = Join-Path $Downloads "Swift-$version-x64.exe"
    $candidate = Get-Command swift.exe -ErrorAction SilentlyContinue
    if (!$candidate -or ((& swift.exe --version 2>&1) -join ' ') -notmatch [regex]::Escape($version)) {
        Get-VerifiedFile $NativeLock.swift.url $installer $NativeLock.swift.sha256
        $p = Start-Process -FilePath $installer -Wait -PassThru -ArgumentList @('-quiet','-norestart','-log',"$DataDir\swift-install.log")
        if ($p.ExitCode -notin @(0,3010)) { throw "Swift installer exit $($p.ExitCode)" }
    }
    foreach ($scope in @('User','Machine')) {
        $variables = [Environment]::GetEnvironmentVariables($scope)
        foreach ($key in @('DEVELOPER_DIR','SDKROOT','TOOLCHAINS','SWIFT_PATH','SWIFT_TOOLCHAIN','SWIFTFLAGS')) {
            if ($variables[$key]) { [Environment]::SetEnvironmentVariable($key,$variables[$key],'Process') }
        }
        $swiftPaths = @($variables['Path'] -split ';' | Where-Object { $_ -match 'Swift' })
        if ($swiftPaths.Count) { $env:Path = ($swiftPaths -join ';') + ';' + $env:Path }
    }
    foreach ($base in @("$env:LOCALAPPDATA\Programs\Swift", "$env:ProgramFiles\Swift")) {
        if (Test-Path -LiteralPath $base) {
            $tool = Get-ChildItem -LiteralPath $base -Recurse -Filter swift.exe -File -ErrorAction SilentlyContinue |
                Where-Object { $_.FullName -match [regex]::Escape($version) } | Select-Object -First 1
            if ($tool) { $env:Path = $tool.DirectoryName + ';' + $env:Path; break }
        }
    }
    $identity = (& swift.exe --version) -join ' '
    if ($LASTEXITCODE -or !$identity.Contains($version) -or $identity -notmatch 'x86_64-.*windows') {
        throw "Unexpected Swift toolchain $identity"
    }
    Write-Host $identity
    $identity | Set-Content "$Reports\swift.txt"
}
