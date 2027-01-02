# Real Win32 pipe, process, cancellation and atomic-file failure paths. This
# compiles the same Engine.cpp as the app; no WinUI app or physical device needed.
param([string]$Destination='')
$ErrorActionPreference='Stop'
. "$PSScriptRoot\..\Build\Host.ps1"
if (!$Destination) { $Destination="$Reports\NativeReliability" }
$Destination=[IO.Path]::GetFullPath($Destination)
$build="$DataDir\native-reliability"
New-Item -ItemType Directory -Force -Path $build,$Destination | Out-Null
if (!(Test-Path "$DataDir\dependencies\json.hpp")) { throw 'Run Windows/Build/Desktop.ps1 to prepare the pinned JSON header first.' }
$system=Get-CimInstance Win32_OperatingSystem
[ordered]@{
    os=$system.Caption; version=$system.Version; build=$system.BuildNumber; nativeArchitecture=$system.OSArchitecture;
    processArchitecture=$env:PROCESSOR_ARCHITECTURE; sdk=$env:WindowsSDKVersion;
    compiler=(Get-Item (Get-Command cl.exe).Source).VersionInfo.ProductVersion
} | ConvertTo-Json | Set-Content "$Destination\environment.json" -Encoding UTF8
$cpp=Join-Path $env:WindowsSdkDir "Include\$env:WindowsSDKVersion\cppwinrt"
$log="$Destination\build.log"
Push-Location $build
try {
    & cl.exe /nologo /utf-8 /std:c++20 /EHsc /O2 /MD /W4 /DNOMINMAX "$Repo\Windows\Tests\DraftCoordinator.cpp" /link "/OUT:$build\DraftCoordinator.exe" *> "$Destination\draft-build.log"
    if ($LASTEXITCODE) { Get-Content "$Destination\draft-build.log" -Tail 50; throw 'Draft coordinator harness did not compile' }
    & "$build\DraftCoordinator.exe" 2>&1 | Tee-Object "$Destination\draft-run.log"
    if ($LASTEXITCODE) { throw 'Draft coordinator regression failed' }
    & cl.exe /nologo /utf-8 /std:c++20 /EHsc /O2 /MD /W4 /bigobj /DAXIOM_ENGINE_HEADLESS /D_WIN32_WINNT=0x0A00 /DNOMINMAX /DWIN32_LEAN_AND_MEAN /DUNICODE /D_UNICODE "/I$cpp" "/I$DataDir\dependencies" "$Repo\Windows\Tests\NativeReliability.cpp" "$Repo\Windows\Desktop\Engine.cpp" /link "/OUT:$build\NativeReliability.exe" ole32.lib advapi32.lib runtimeobject.lib WindowsApp.lib /DYNAMICBASE /NXCOMPAT *> $log
    if ($LASTEXITCODE) { Get-Content $log -Tail 50; throw 'Native reliability harness did not compile' }
    & "$build\NativeReliability.exe" $Destination 2>&1 | Tee-Object "$Destination\run.log"
    if ($LASTEXITCODE) { throw 'Native reliability failure; see NativeReliability.json and native-engine.log' }
} finally { Pop-Location }
