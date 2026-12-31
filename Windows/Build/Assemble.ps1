. "$PSScriptRoot\Host.ps1"
$out = "$DataDir\desktop\Release"
foreach ($product in @('desktop\Release\Axiom.exe','engine\axiom.exe','engine\axiom-mcp.exe','engine\AxiomNative.dll')) {
    if (!(Test-Path "$DataDir\$product")) { throw "Missing product $product" }
}
New-Item -ItemType Directory -Force -Path "$out\bin" | Out-Null
Copy-Item "$DataDir\engine\*" "$out\bin" -Force -Recurse
Get-ChildItem "$out\bin\Licenses" -File -Recurse | ForEach-Object { $_.FullName.Substring($out.Length+1) } | Set-Content "$Reports\licenses.txt"
