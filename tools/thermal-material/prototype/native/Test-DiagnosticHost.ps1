[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$vswhere=Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
$vs=& $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if(!$vs){throw 'MSVC x64 compiler not installed.'}
$vcvars=Join-Path $vs 'VC/Auxiliary/Build/vcvars64.bat'
$build=Join-Path $PSScriptRoot 'build-diagnostic'
New-Item -ItemType Directory -Path $build -Force | Out-Null
$source=Join-Path $PSScriptRoot 'native_camera_diagnostic_test.cpp'
$windowsSource=Join-Path $PSScriptRoot 'native_camera_diagnostic_windows.cpp'
$commands=@"
@echo off
call "$vcvars" >nul
if not "%errorlevel%"=="0" exit /b 1
cd /d "$build"
cl /nologo /utf-8 /W4 /WX /EHsc /std:c++17 /O2 /MT /c "$windowsSource" /Fo:NativeCameraDiagnosticWindows.obj
if not "%errorlevel%"=="0" exit /b 1
cl /nologo /utf-8 /W4 /WX /EHsc /std:c++17 /O2 /MT "$source" /Fe:NativeCameraDiagnosticTest.exe
if not "%errorlevel%"=="0" exit /b 1
NativeCameraDiagnosticTest.exe
exit /b %errorlevel%
"@
$batch=Join-Path $build 'compile.cmd'
[IO.File]::WriteAllText($batch,$commands,[Text.Encoding]::Default)
& $batch 2>&1 | Tee-Object -FilePath (Join-Path $build 'test.log')
if($LASTEXITCODE -ne 0){throw 'Standalone diagnostic host build/tests failed.'}
# Compile the Windows factory, but NEVER call it or load any target module.
