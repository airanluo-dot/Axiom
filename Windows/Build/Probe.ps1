. "$PSScriptRoot\Host.ps1"
Add-Type -AssemblyName System.Windows.Forms
$os = Get-CimInstance Win32_OperatingSystem
$info = [ordered]@{
    commit = (git rev-parse HEAD)
    tree = (git rev-parse 'HEAD^{tree}')
    platform = $os.Caption
    version = $os.Version
    architecture = $env:PROCESSOR_ARCHITECTURE
    vsVersion = (& $VsWhere -latest -property installationVersion)
    windowsSDK = $env:WindowsSDKVersion
    session = [System.Diagnostics.Process]::GetCurrentProcess().SessionId
    interactive = [Environment]::UserInteractive
    display = [System.Windows.Forms.SystemInformation]::VirtualScreen.ToString()
    cores = [Environment]::ProcessorCount
    memoryGiB = [math]::Round($os.TotalVisibleMemorySize/1MB)
    packages = @{}
}
foreach ($pkg in @('microsoft.windowsappsdk','microsoft.windows.cppwinrt','microsoft.windows.sdk.buildtools')) {
    try { $info.packages[$pkg] = @((Invoke-RestMethod "https://api.nuget.org/v3-flatcontainer/$pkg/index.json").versions | Where-Object { $_ -notmatch '-' } | Select-Object -Last 3) }
    catch { $info.packages[$pkg] = 'lookup failed' }
}
$info | ConvertTo-Json -Depth 5 | Tee-Object "$Reports\host.json"
