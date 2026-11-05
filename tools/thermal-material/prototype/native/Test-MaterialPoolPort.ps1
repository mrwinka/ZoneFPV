[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$frozen=@{
  'native_material_holder_provider.h'='f53ddc7ef1344afcd4e572352d91f9be578589842c2a1d761d90da5a72a9bd42'
  'native_material_holder_test.cpp'='4b7de1b43b6687bbfbe3190ecea485d9459827eb06a1dbd134571d73a88fc3e3'
}
foreach($name in $frozen.Keys){
  if((Get-FileHash -LiteralPath (Join-Path $PSScriptRoot $name) -Algorithm SHA256).Hash.ToLowerInvariant() -ne $frozen[$name]){throw "Frozen input changed: $name"}
}
$vswhere=Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
$vs=& $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if(!$vs){throw 'MSVC x64 compiler not installed.'}
$vcvars=Join-Path $vs 'VC/Auxiliary/Build/vcvars64.bat'
$build=Join-Path $PSScriptRoot 'build-pool-port'
New-Item -ItemType Directory -Path $build -Force | Out-Null
$source=Join-Path $PSScriptRoot 'native_material_pool_port_test.cpp'
$production=Join-Path $build 'PoolPortProduction.cpp'
$include=(Join-Path $PSScriptRoot 'native_material_pool_port.h').Replace('\','/')
[IO.File]::WriteAllText($production,@"
#include "$include"
static_assert(!std::is_copy_constructible<zonefpv::material_pool_port::Port>::value);
static_assert(std::is_trivially_copyable<zonefpv::material_pool_port::RawProof>::value);
static_assert(std::is_trivially_copyable<zonefpv::material_pool_port::Outcome>::value);
"@,[Text.Encoding]::UTF8)
$commands=@"
@echo off
call "$vcvars" >nul
if not "%errorlevel%"=="0" exit /b 1
cd /d "$build"
cl /nologo /utf-8 /W4 /WX /EHsc /std:c++17 /O2 /MT /c "$production" /Fo:PoolPortProduction.obj
if not "%errorlevel%"=="0" exit /b 1
cl /nologo /utf-8 /W4 /WX /EHsc /std:c++17 /O2 /MT "$source" /Fe:NativeMaterialPoolPortTest.exe
if not "%errorlevel%"=="0" exit /b 1
NativeMaterialPoolPortTest.exe
exit /b %errorlevel%
"@
$batch=Join-Path $build 'compile.cmd'
[IO.File]::WriteAllText($batch,$commands,[Text.Encoding]::Default)
& $batch 2>&1 | Tee-Object -FilePath (Join-Path $build 'test.log')
if($LASTEXITCODE -ne 0){throw 'Standalone typed material pool port build/tests failed.'}
# Only our fixture EXE runs. No actual DLL/editor/game/module loads.
