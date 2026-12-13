[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$vswhere=Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
$vs=& $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if(!$vs){throw 'MSVC x64 compiler not installed.'}
$vcvars=Join-Path $vs 'VC/Auxiliary/Build/vcvars64.bat'
$build=Join-Path $PSScriptRoot 'build/native-thermal-runtime'
New-Item -ItemType Directory -Path $build -Force | Out-Null
$commands=@"
@echo off
call "$vcvars" >nul
if not "%errorlevel%"=="0" exit /b 1
cd /d "$build"
cl /nologo /utf-8 /W4 /WX /EHsc /std:c++17 /O2 /MT "$PSScriptRoot\src\native_thermal_rpc_test.cpp" /Fe:NativeThermalRpcTest.exe
if not "%errorlevel%"=="0" exit /b 1
NativeThermalRpcTest.exe
if not "%errorlevel%"=="0" exit /b 1
cl /nologo /utf-8 /W4 /WX /EHsc /std:c++17 /O2 /MT "$PSScriptRoot\tools\thermal-material\prototype\native\native_material_pool_port_test.cpp" "$PSScriptRoot\src\native_thermal_host.cpp" /Fe:NativeThermalPoolTest.exe
if not "%errorlevel%"=="0" exit /b 1
NativeThermalPoolTest.exe
if not "%errorlevel%"=="0" exit /b 1
cl /nologo /utf-8 /W4 /WX /EHsc /std:c++17 /O2 /MT "$PSScriptRoot\tools\thermal-material\prototype\native\native_camera_view_test.cpp" "$PSScriptRoot\tools\thermal-material\prototype\native\native_camera_diagnostic_windows.cpp" "$PSScriptRoot\src\native_thermal_host.cpp" /Fe:NativeThermalViewTest.exe
if not "%errorlevel%"=="0" exit /b 1
NativeThermalViewTest.exe
exit /b %errorlevel%
"@
$batch=Join-Path $build 'compile.cmd'
[IO.File]::WriteAllText($batch,$commands,[Text.Encoding]::Default)
& $batch 2>&1 | Tee-Object -FilePath (Join-Path $build 'test.log')
if($LASTEXITCODE -ne 0){throw 'Native thermal runtime contract tests failed.'}
