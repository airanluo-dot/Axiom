. "$PSScriptRoot\Host.ps1"
$ErrorActionPreference='Stop'
$log="$Reports\render-build.log"
$render="$DataDir\render"
$prefix="$render\stage"
$bin="$DataDir\desktop\Release\bin"
$cpp=Join-Path $env:WindowsSdkDir "Include\$env:WindowsSDKVersion\cppwinrt"
$env:INCLUDE="$cpp;$env:INCLUDE"
function Invoke-RendererBuild([string]$Program, [string[]]$Arguments) {
    & $Program @Arguments *>> $log
    if ($LASTEXITCODE) { throw "$Program failed, see render-build.log" }
}
try {
    New-Item -ItemType Directory -Path $render,$prefix,$bin,"$bin\Licenses" -Force | Out-Null
    $deps=(Get-Content "$PSScriptRoot\Render.lock.json" -Raw | ConvertFrom-Json).libraries
    Copy-Item "$PSScriptRoot\Render.lock.json" "$bin\Licenses\Render.lock.json"
    foreach($item in $deps) {
        $archive=Join-Path $Downloads $item.archive
        Get-VerifiedFile $item.url $archive $item.sha256
        Invoke-RendererBuild 'tar.exe' @('-C',$render,'-xzf',$archive)
        $folder="$render\$($item.name)-$($item.version)"
        Copy-Item "$folder\LICENSE" "$bin\Licenses\$($item.name)-LICENSE.txt"
    }
    $flags=@('-G','Ninja','-DCMAKE_BUILD_TYPE=Release','-DCMAKE_POLICY_VERSION_MINIMUM=3.5',
             "-DCMAKE_INSTALL_PREFIX=$prefix",'-DCMAKE_INSTALL_LIBDIR=lib')
    Invoke-RendererBuild 'cmake.exe' (@('-S',"$render\zlib-$($deps[0].version)",'-B',"$render\z-build",
        '-DZLIB_BUILD_SHARED=OFF','-DZLIB_BUILD_STATIC=ON','-DZLIB_BUILD_TESTING=OFF')+$flags)
    Invoke-RendererBuild 'cmake.exe' @('--build',"$render\z-build",'--target','install','--parallel','4')
    $zlib=(Get-ChildItem "$prefix\lib" -File -Filter '*.lib' | Where-Object { $_.BaseName -match 'z' } | Select-Object -First 1).FullName
    if (!$zlib) { throw 'No static zlib output' }
    Invoke-RendererBuild 'cmake.exe' (@('-S',"$render\libharu-$($deps[1].version)",'-B',"$render\pdf-build",
        '-DBUILD_SHARED_LIBS=OFF','-DCMAKE_DISABLE_FIND_PACKAGE_PNG=TRUE',"-DZLIB_LIBRARY=$zlib","-DZLIB_INCLUDE_DIR=$prefix\include")+$flags)
    Invoke-RendererBuild 'cmake.exe' @('--build',"$render\pdf-build",'--target','install','--parallel','4')
    $pdf=(Get-ChildItem "$prefix\lib" -File -Filter '*hpdf*.lib' | Select-Object -First 1).FullName
    if (!$pdf -or !(Select-String -Path "$prefix\include\hpdf_config.h" -Pattern '^#define LIBHPDF_HAVE_ZLIB')) {
        throw 'Missing static libharu with lossless compression'
    }
    Push-Location $render
    try {
        Invoke-RendererBuild 'cl.exe' @('/nologo','/utf-8','/std:c++20','/EHsc','/O2','/MD','/W3','/bigobj','/MP2',
            '/DAXIOM_RENDER_LIBRARY','/D_WIN32_WINNT=0x0A00','/DNOMINMAX','/DWIN32_LEAN_AND_MEAN','/DUNICODE','/D_UNICODE',
            "/I$prefix\include","/I$DataDir\dependencies",'/LD',"$Repo\Windows\Export\Renderer.cpp","$Repo\Windows\Export\Paper.cpp",
            "$Repo\Windows\Desktop\Drawing.cpp","$Repo\Windows\Desktop\Formula.cpp",'/link',"/OUT:$bin\AxiomRender.dll",
            "/IMPLIB:$render\AxiomRender.lib",$pdf,$zlib,'windowscodecs.lib','d2d1.lib','dwrite.lib','user32.lib',
            'ole32.lib','crypt32.lib','runtimeobject.lib','WindowsApp.lib','/DYNAMICBASE','/NXCOMPAT')
    } finally { Pop-Location }
    (Get-FileHash "$bin\AxiomRender.dll").Hash | Set-Content "$Reports\renderer-sha256.txt"
} catch {
    $_ | Out-String | Set-Content "$Reports\renderer-error.txt"
    if (Test-Path $log) { Get-Content $log -Tail 24 }
    throw
}
