[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$vswhere=Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
$vs=& $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if(!$vs){throw 'MSVC x64 compiler not installed.'}
$vcvars=Join-Path $vs 'VC/Auxiliary/Build/vcvars64.bat'
$build=Join-Path $PSScriptRoot 'build-diagnostic-glue'
New-Item -ItemType Directory -Path $build -Force | Out-Null
$test=Join-Path $PSScriptRoot 'native_camera_diagnostic_glue_test.cpp'
$glue=Join-Path $PSScriptRoot 'native_camera_diagnostic_glue_windows.cpp'
$factory=Join-Path $PSScriptRoot 'native_camera_diagnostic_windows.cpp'
$commands=@"
@echo off
call "$vcvars" >nul
if not "%errorlevel%"=="0" exit /b 1
cd /d "$build"
cl /nologo /utf-8 /W4 /WX /EHsc /std:c++17 /O2 /MT "$test" "$glue" "$factory" /Fe:NativeCameraDiagnosticGlueTest.exe
if not "%errorlevel%"=="0" exit /b 1
NativeCameraDiagnosticGlueTest.exe
exit /b %errorlevel%
"@
$batch=Join-Path $build 'compile.cmd'
[IO.File]::WriteAllText($batch,$commands,[Text.Encoding]::Default)
& $batch 2>&1 | Tee-Object -FilePath (Join-Path $build 'test.log')
if($LASTEXITCODE -ne 0){throw 'Standalone diagnostic glue build/tests failed.'}
# Actual Windows adapter+factory are linked, but tests NEVER call the factory
# or the zero-ABI exports. Only fake hosts and temporary owned test files run.
