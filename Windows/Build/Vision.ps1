. "$PSScriptRoot\Host.ps1"
try {
    $cpp = Join-Path $env:WindowsSdkDir "Include\$env:WindowsSDKVersion\cppwinrt"
    if (!(Test-Path "$cpp\winrt\base.h")) { throw "Missing SDK WinRT projections: $cpp" }
    $env:INCLUDE = "$cpp;$env:INCLUDE"
    python.exe -u Windows/Build/vision.py *> "$Reports\vision-build.log"
    if ($LASTEXITCODE) { Get-Content "$Reports\vision-build.log" -Tail 30; throw 'Native Windows recognition build failed' }
    $dest = "$DataDir\desktop\Release\bin\vision"
    New-Item -ItemType Directory -Path $dest -Force | Out-Null
    Copy-Item "$DataDir\vision\*" $dest -Recurse -Force
} catch {
    $_ | Out-String | Set-Content "$Reports\vision-error.txt"
    throw
}
