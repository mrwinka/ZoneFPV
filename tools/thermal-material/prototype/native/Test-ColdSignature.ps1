$ErrorActionPreference = 'Stop'
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
$installation = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $installation) { throw 'MSVC x64 compiler not installed.' }
$vcvars = Join-Path $installation 'VC/Auxiliary/Build/vcvars64.bat'
$build = Join-Path $PSScriptRoot 'build-cold-signature'
New-Item -ItemType Directory -Path $build -Force | Out-Null
$source = Join-Path $PSScriptRoot 'native_camera_cold_signature_test.cpp'
$commands = @"
@echo off
call "$vcvars" >nul
if not "%errorlevel%"=="0" exit /b 1
cd /d "$build"
cl /nologo /utf-8 /W4 /WX /EHsc /std:c++17 /O2 /MT "$source" /Fe:NativeCameraColdSignatureTest.exe
if not "%errorlevel%"=="0" exit /b 1
NativeCameraColdSignatureTest.exe
exit /b %errorlevel%
"@
$batch = Join-Path $build 'compile.cmd'
[IO.File]::WriteAllText($batch, $commands, [Text.Encoding]::Default)
& $batch 2>&1 | Tee-Object -FilePath (Join-Path $build 'test.log')
if ($LASTEXITCODE -ne 0) { throw 'Standalone cold signature build/tests failed.' }
