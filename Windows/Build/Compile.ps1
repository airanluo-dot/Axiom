. "$PSScriptRoot\Host.ps1"
Start-VerifiedSwift
python script/version.py
if ($LASTEXITCODE) { throw 'Version source failure' }
swift.exe -print-target-info | Set-Content "$Reports\swift-target.json"
swift.exe package dump-package 1>"$Reports\package.json" 2>"$Reports\manifest-errors.txt"
if ($LASTEXITCODE) { Get-Content "$Reports\manifest-errors.txt"; throw 'Manifest failed' }
foreach ($target in @('AxiomAutomation', 'AxiomCLI', 'AxiomMCP')) {
    & swift.exe build -c debug --jobs 4 --target $target *> "$Reports\$target.log"
    if ($LASTEXITCODE) {
        Get-Content "$Reports\$target.log" | Where-Object { $_ -match 'error:|fatal error' } | Select-Object -Unique -First 45
        throw "Compilation failed: $target"
    }
    Get-Content "$Reports\$target.log" -Tail 3
}
