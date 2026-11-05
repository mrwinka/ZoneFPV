[CmdletBinding()]
param([switch]$NoStage)
$ErrorActionPreference='Stop'
$vswhere=Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
$vs=& $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if(!$vs){throw 'MSVC x64 compiler not installed.'}
$vcvars=Join-Path $vs 'VC/Auxiliary/Build/vcvars64.bat'
$build=Join-Path $PSScriptRoot 'build/native-sensory'
New-Item -ItemType Directory -Path $build -Force | Out-Null
$minhook=Join-Path $PSScriptRoot 'src/third_party/minhook/minhook'
# This checked-in profile matches the qualified RC3 sensory source and DLL.
# It is specific to its exact game executable; it is not a universal signature.
$profile=Join-Path $PSScriptRoot 'src/sensory_profile.h'
if(!(Test-Path -LiteralPath $profile -PathType Leaf)){throw 'Matching src/sensory_profile.h is required.'}
$commands=@"
@echo off
call "$vcvars" >nul
if errorlevel 1 exit /b 1
cd /d "$build"
cl /nologo /W3 /O2 /MT /c /TC "$minhook\buffer.c" "$minhook\hook.c" "$minhook\trampoline.c" "$minhook\hde\hde64.c"
if errorlevel 1 exit /b 1
cl /nologo /utf-8 /W4 /EHsc /std:c++17 /O2 /MT /LD "$PSScriptRoot\src\native_sensory_gate.cpp" buffer.obj hook.obj trampoline.obj hde64.obj /link /OUT:ZoneFPVSensory.dll /IMPLIB:ZoneFPVSensory.lib /DYNAMICBASE /NXCOMPAT
exit /b %errorlevel%
"@
$batch=Join-Path $build 'compile.cmd'
[IO.File]::WriteAllText($batch,$commands,[Text.Encoding]::Default)
& $batch
if($LASTEXITCODE -ne 0){throw 'Sensory gate build failed.'}
if(-not $NoStage){
    Copy-Item -LiteralPath (Join-Path $build 'ZoneFPVSensory.dll') -Destination (Join-Path $PSScriptRoot 'mod/ZoneFPVSensory.dll') -Force
}
Write-Output $(if($NoStage){'Sensory gate rebuilt; NoStage preserved mod/ZoneFPVSensory.dll.'}else{'Sensory gate rebuilt.'})
