# Read the immutable published x64 Build 85 only. Administrative extraction
# does not install it or change shell registration. Keep before-results apart
# from the mandatory fixed-binary assertions in the following workflow steps.
$ErrorActionPreference='Stop'
. "$PSScriptRoot\..\Build\Host.ps1"
$folder="$DataDir\baseline85"
$package="$folder\Axiom-0.1.0-beta.1-Windows-x64-85.msi"
$expected='768ef21278a80015aa8ae0ad68ecbdea12eb70043b9cb55df68096da7694a140'
$destination="$Reports\baseline85"
New-Item -ItemType Directory -Force -Path $folder,$destination | Out-Null
Get-VerifiedFile 'https://github.com/airanluo-dot/Axiom/releases/download/windows-v0.1.0-beta.1/Axiom-0.1.0-beta.1-Windows-x64-85.msi' $package $expected
$extract="$folder\extracted"
$process=Start-Process "$env:SystemRoot\system32\msiexec.exe" -ArgumentList @('/a',('"'+$package+'"'),'/qn',('TARGETDIR="'+$extract+'"'),'/L*v',('"'+$destination+'\extract.log"')) -Wait -PassThru
if($process.ExitCode-ne 0){throw "Baseline administrative extraction failed: $($process.ExitCode)"}
$apps=@(Get-ChildItem $extract -Recurse -File -Filter 'Axiom.exe' | Where-Object {
    $_.Name-ceq 'Axiom.exe' -and (Test-Path (Join-Path $_.DirectoryName 'Microsoft.UI.Xaml.dll'))
})
if($apps.Count-ne 1){throw 'Baseline WinUI desktop was not found uniquely'}
@{sourceCommit='10c6e06f08e0a13b44e702c32a72dfeb7b549093';sha256=$expected;
    evidenceCommit=(git rev-parse HEAD);sourceRun=$env:GITHUB_RUN_ID;
    sourceRunURL="https://github.com/$env:GITHUB_REPOSITORY/actions/runs/$env:GITHUB_RUN_ID";
    mode='unchanged released Build 85; expected failures recorded separately; identical driver evidence may be reused'} |
    ConvertTo-Json | Set-Content "$destination\Identity.json" -Encoding UTF8
try {
    foreach($test in @('DraftReliability','InkReliability')) {
        & powershell.exe -NoProfile -STA -File "$PSScriptRoot\$test.ps1" -Folder $apps[0].DirectoryName -Destination "$destination\$test" -Baseline *> "$destination\$test.log"
        if($LASTEXITCODE){throw "Baseline harness did not complete: $test"}
    }
} finally {
    # Only this fresh administrative image; evidence remains under reports.
    Remove-Item $extract -Recurse -Force
    Remove-Item $package -Force
}
