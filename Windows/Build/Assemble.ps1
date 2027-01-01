. "$PSScriptRoot\Host.ps1"
$out = "$DataDir\desktop\Release"
foreach ($product in @('desktop\Release\Axiom.exe','engine\axiom.exe','engine\axiom-mcp.exe','engine\AxiomNative.dll')) {
    if (!(Test-Path "$DataDir\$product")) { throw "Missing product $product" }
}
New-Item -ItemType Directory -Force -Path "$out\bin" | Out-Null
Copy-Item "$DataDir\engine\*" "$out\bin" -Force -Recurse
Get-ChildItem "$out\bin\Licenses" -File -Recurse | ForEach-Object { $_.FullName.Substring($out.Length+1) } | Set-Content "$Reports\licenses.txt"

python.exe Windows/Build/sources.py --notices "$out\Licenses"
if ($LASTEXITCODE) { throw 'Unable to assemble dependency notice files' }
# Keep the original NuGet distribution notices beside the program.
$assets = Get-Content "$Reports\project.assets.json" -Raw | ConvertFrom-Json
foreach ($key in $assets.libraries.PSObject.Properties.Name) {
    $library = $assets.libraries.$key
    if (!$library.path -or $key -match 'WebView2') { continue }
    $root = $assets.packageFolders.PSObject.Properties.Name | Where-Object { Test-Path (Join-Path $_ $library.path) } | Select-Object -First 1
    if (!$root) { continue }
    $folder = Join-Path $root $library.path
    $relative = $key.Replace('/','-')
    foreach ($entry in @($library.files)) {
        if ($entry -notmatch '(?i)(^|/)(license(s)?|third[ ._-]?party[ ._-]?notices|notice|license[ ._-]?terms)(\.(md|txt|rtf))?$') { continue }
        $source = Join-Path $folder $entry
        if (!(Test-Path -LiteralPath $source -PathType Leaf)) { continue }
        $name = $relative + '-' + $entry.Replace('/','-')
        if (!$name.EndsWith('.txt')) { $name += '.txt' }
        Copy-Item -LiteralPath $source -Destination "$out\Licenses\$name" -Force
    }
}
Get-ChildItem "$out\Licenses" -File | ForEach-Object { $_.Name } | Set-Content "$Reports\desktop-licenses.txt"
