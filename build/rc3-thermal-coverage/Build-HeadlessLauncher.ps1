[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$vswhere=Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
$taskVS=& $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if(!$taskVS){throw 'MSVC x64 compiler missing'}
$taskVC=Join-Path $taskVS 'VC/Auxiliary/Build/vcvars64.bat'
$taskSource=Join-Path $PSScriptRoot 'headless_cooker_launcher.cpp'
$taskExe=Join-Path $PSScriptRoot 'ZoneFPVHeadlessCooker.exe'
$taskObjects=Join-Path $PSScriptRoot 'launcher-objects'
if((Test-Path -LiteralPath $taskExe) -or (Test-Path -LiteralPath $taskObjects)){throw 'Launcher build outputs already exist; preserve the prior attempt.'}
New-Item -ItemType Directory -Path $taskObjects|Out-Null
$taskBatch=@"
@echo off
call "$taskVC" >nul
if not "%errorlevel%"=="0" exit /b 1
cd /d "$taskObjects"
cl /nologo /utf-8 /W4 /WX /EHsc /std:c++17 /O2 /MT "$taskSource" /Fe:"$taskExe" /link bcrypt.lib shell32.lib
if not "%errorlevel%"=="0" exit /b 1
"$taskExe" --self-test
exit /b %errorlevel%
"@
$taskBatchPath=Join-Path $taskObjects 'build.cmd'
$taskBatch|Set-Content -LiteralPath $taskBatchPath -Encoding ascii
& cmd.exe /d /c $taskBatchPath
if($LASTEXITCODE -ne 0){throw 'Owned launcher compiler/isolated argument checks failed. SDK was not invoked.'}
Get-FileHash -LiteralPath $taskSource,$taskExe -Algorithm SHA256|Select-Object Path,Hash
Write-Output 'PASS launcher build and isolated argument/quoting guards; no SDK launched.'
