param([ValidateSet('debug','release')] [string]$Configuration = 'debug')
. "$PSScriptRoot\Host.ps1"
Start-VerifiedSwift
python script/version.py
if ($LASTEXITCODE) { throw 'Version source failure' }
$native = "$DataDir\native"
if (!(Test-Path "$native\AxiomNative.lib")) { throw 'Build the UCRT native ABI before Swift linking' }
$env:LIB = "$native;$env:LIB"
swift.exe -print-target-info | Set-Content "$Reports\swift-target.json"
swift.exe package dump-package 1>"$Reports\package.json" 2>"$Reports\manifest-errors.txt"
if ($LASTEXITCODE) { Get-Content "$Reports\manifest-errors.txt"; throw 'Manifest failed' }
foreach ($product in @('axiom','axiom-mcp')) {
    & swift.exe build -c $Configuration --jobs 4 --product $product -Xlinker "/LIBPATH:$native" *> "$Reports\$product.log"
    if ($LASTEXITCODE) {
        Get-Content "$Reports\$product.log" | Where-Object { $_ -match 'error:|fatal error' } | Select-Object -Unique -First 45
        throw "Build failed: $product"
    }
    Get-Content "$Reports\$product.log" -Tail 3
}
$bin = & swift.exe build -c $Configuration --show-bin-path | Select-Object -Last 1
if (!(Test-Path "$bin\axiom.exe")) {
    $bin = (Get-ChildItem .build -Recurse -Filter axiom.exe -File | Where-Object { $_.DirectoryName -match $Configuration } | Select-Object -First 1).DirectoryName
}
if (!(Test-Path "$bin\axiom-mcp.exe")) { throw "No binaries in $bin" }
Get-ChildItem -Recurse -File -Path $bin | ForEach-Object { $_.FullName.Substring($bin.Length) } | Set-Content "$Reports\products.txt"
python -u Windows/Build/stage.py --bin $bin 2>&1 | Tee-Object "$Reports\stage.log"
if ($LASTEXITCODE) { throw 'Engine staging failed' }
