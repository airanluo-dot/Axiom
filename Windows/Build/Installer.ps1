. "$PSScriptRoot\Host.ps1"
$ErrorActionPreference = 'Stop'
try {
    # The Windows Installer bindings are present in CPython 3.12. The packaged
    # program and its installer never invoke or ship Python.
    $py = Get-Command python.exe | Select-Object -First 1 -ExpandProperty Source
    $runtime = & $py -c 'import sys; print(sys.version_info[:2] == (3, 12) and sys.maxsize>2**32)'
    if ($runtime -ne 'True' -and $env:RUNNER_TOOL_CACHE) {
        $py = Get-ChildItem "$env:RUNNER_TOOL_CACHE\Python\3.12.*\x64\python.exe" |
            Sort-Object FullName -Descending | Select-Object -First 1 -ExpandProperty FullName
    }
    if (!$py) { throw 'The build requires CPython 3.12 x64.' }
    & $py -u Windows/Build/installer.py 2>&1 | Tee-Object "$Reports\installer.log"
    if ($LASTEXITCODE) { throw "Windows Installer database creation failed, exit $LASTEXITCODE" }
} catch {
    $_ | Out-String | Set-Content "$Reports\installer-error.txt"
    throw
}
