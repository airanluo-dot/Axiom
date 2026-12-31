param([ValidateSet('Debug','Release')] [string]$Configuration = 'Release')
. "$PSScriptRoot\Host.ps1"
$desktop = Join-Path $Repo 'Windows\Desktop'
$project = Join-Path $desktop 'Axiom.vcxproj'
$out = Join-Path $DataDir "desktop\$Configuration"
$deps = Join-Path $DataDir 'dependencies'
$ErrorActionPreference = 'Stop'
try {
    New-Item -ItemType Directory -Force -Path $deps | Out-Null
    $version = (python script/version.py | ConvertFrom-Json)
    if ($LASTEXITCODE -or $version.build -gt 65535) { throw 'Cannot generate Windows version fields' }
    foreach ($item in (Get-Content "$PSScriptRoot\Desktop.lock.json" -Raw | ConvertFrom-Json).libraries) {
        Get-VerifiedFile $item.url "$deps\$($item.file)" $item.sha256
    }
    $arguments = @('/restore','/m:2','/nologo','/verbosity:minimal','/p:Platform=x64',"/p:Configuration=$Configuration",
        '/p:PreferredToolArchitecture=x64','/p:BuildInParallel=true','/p:RestoreSources=https://api.nuget.org/v3/index.json',
        '/p:RestoreIgnoreFailedSources=false')
    if (Test-Path "$desktop\packages.lock.json") { $arguments += '/p:RestoreLockedMode=true' }
    & msbuild.exe $project @arguments *> "$Reports\desktop-build.log"
    $result = $LASTEXITCODE
    if ($result) {
        Get-Content "$Reports\desktop-build.log" | Select-String -Pattern 'error|exception|failed' | Select-Object -First 40
        throw "WinUI project failed with exit $result"
    }
    if (!(Test-Path "$out\Axiom.exe")) { throw "Expected $out\Axiom.exe" }
    if (!(Test-Path "$out\Microsoft.UI.Xaml.dll")) { throw 'Windows App SDK self-contained deployment is missing' }
    $vc = Get-ChildItem "$env:VCToolsRedistDir\x64" -Directory -Filter "Microsoft.VC*.CRT" | Sort-Object Name -Descending | Select-Object -First 1
    if (!$vc) { throw 'VC runtime was not found' }
    Copy-Item "$($vc.FullName)\*.dll" $out -Force
    New-Item -ItemType Directory -Path "$out\Assets","$out\Licenses","$out\Examples" -Force | Out-Null
    Copy-Item "$desktop\Assets\Axiom.png","$desktop\Assets\Axiom.ico" "$out\Assets" -Force
    Copy-Item "$deps\nlohmann-LICENSE.MIT" "$out\Licenses"
    Copy-Item "$Repo\Windows\Examples\*.axiom" "$out\Examples"
    $app = Get-Item "$out\Axiom.exe"
    & dumpbin.exe /nologo /headers /dependents $app.FullName > "$Reports\desktop-pe.txt"
    if ($LASTEXITCODE -or !(Select-String -Path "$Reports\desktop-pe.txt" -Pattern '8664 machine')) { throw 'Unexpected PE architecture' }
    $metadata = [ordered]@{
        commit = (git rev-parse HEAD)
        product = $app.VersionInfo.ProductName
        version = $app.VersionInfo.ProductVersion
        file = $app.VersionInfo.FileVersion
        hash = (Get-FileHash $app.FullName).Hash.ToLowerInvariant()
    }
    $metadata | ConvertTo-Json | Tee-Object "$Reports\desktop.json"
    if ($metadata.version -ne $version.semver -or $metadata.file -ne "$($version.marketing).$($version.build)") {
        throw 'PE version resources differ from Version.json'
    }
} catch {
    $_ | Out-String | Set-Content "$Reports\desktop-error.txt"
    throw
} finally {
    foreach ($file in @("$desktop\packages.lock.json","$desktop\obj\project.assets.json")) {
        if (Test-Path $file) { Copy-Item $file $Reports -Force }
    }
    if (Test-Path $out) {
        Get-ChildItem $out -Recurse -File | ForEach-Object { $_.FullName.Substring($out.Length+1) } | Set-Content "$Reports\desktop-files.txt"
    }
}
