param([string]$ReleaseRoot)
$ErrorActionPreference='Stop'
function Get-TestFileHash([string]$LiteralPath){
    # Test harness snapshot hash; avoids the same optional module dependency.
    $stream=$null;$algorithm=$null
    try{$stream=[IO.File]::OpenRead($LiteralPath);$algorithm=[Security.Cryptography.SHA256]::Create();return [pscustomobject]@{Hash=[BitConverter]::ToString($algorithm.ComputeHash($stream)).Replace('-','')}}
    finally{if($algorithm){$algorithm.Dispose()};if($stream){$stream.Dispose()}}
}
$project=if($ReleaseRoot){(Resolve-Path -LiteralPath $ReleaseRoot).Path}else{Split-Path $PSScriptRoot -Parent}
# Exercise the same pure transformation used by the installer without running
# any installation for these line-format/order cases.
$tokens=$null;$parseErrors=$null
$installerAst=[Management.Automation.Language.Parser]::ParseFile((Join-Path $project 'Install-Mod.ps1'),[ref]$tokens,[ref]$parseErrors)
if($parseErrors.Count){throw 'Install-Mod.ps1 did not parse.'}
$orderFunction=$installerAst.Find({param($node)$node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-ZoneFpvEnabledModList'},$false)
if(!$orderFunction){throw 'Installer mod-order transformation missing.'}
. ([scriptblock]::Create($orderFunction.Extent.Text))
$warning='; Built-in keybinds, do not move up!'
$orderCases=@(
    @{Name='empty';Text='';Expected="ZoneFPV : 1`r`n"},
    @{Name='plain no final newline';Text='OtherMod : 1';Expected="OtherMod : 1`r`nZoneFPV : 1"},
    @{Name='fresh built-in tail';Text="OtherMod : 1`r`n`r`n$warning`r`nKeybinds : 1`r`n";Expected="OtherMod : 1`r`nZoneFPV : 1`r`n`r`n$warning`r`nKeybinds : 1`r`n"},
    @{Name='migrate below built-ins';Text="OtherMod : 1`r`n`r`n$warning`r`nKeybinds : 1`r`nZoneFPV : 0`r`n";Expected="OtherMod : 1`r`nZoneFPV : 1`r`n`r`n$warning`r`nKeybinds : 1`r`n"},
    @{Name='retain earlier load position';Text="ZoneFPV : 0`nOtherMod : 1`n$warning`nKeybinds : 1`n";Expected="ZoneFPV : 1`nOtherMod : 1`n$warning`nKeybinds : 1`n"},
    @{Name='duplicates and inline comments';Text="OtherMod : 1`n$warning`nKeybinds : 1`n zonefpv : 0 ; first explanation`nZoneFPV : 1 # duplicate explanation`n";Expected="OtherMod : 1`nZoneFPV : 1 ; first explanation`n$warning`nKeybinds : 1`n# duplicate explanation`n"},
    @{Name='Keybinds without marker';Text="OtherMod : 1`r`n; Keep this input comment`r`nKeybinds : 0`r`n";Expected="OtherMod : 1`r`nZoneFPV : 1`r`n; Keep this input comment`r`nKeybinds : 0`r`n"},
    @{Name='marker without Keybinds';Text="OtherMod : 1`n; Built-in mods, do not move up!`n";Expected="OtherMod : 1`nZoneFPV : 1`n; Built-in mods, do not move up!`n"},
    @{Name='comments and similar names';Text="; ZoneFPV : 0`nZoneFPVExtra : 1`nKeybinds : 1`n";Expected="; ZoneFPV : 0`nZoneFPVExtra : 1`nZoneFPV : 1`nKeybinds : 1`n"},
    @{Name='mixed line endings';Text="A : 1`r`nB : 0`n$warning`r`nKeybinds : 1";Expected="A : 1`r`nB : 0`nZoneFPV : 1`r`n$warning`r`nKeybinds : 1"},
    @{Name='CR-only file';Text="OtherMod : 1`r$warning`rKeybinds : 1`r";Expected="OtherMod : 1`rZoneFPV : 1`r$warning`rKeybinds : 1`r"},
    @{Name='repair malformed duplicate';Text="ZoneFPV : disabled`nOtherMod : 1`nZONEFPV : 2`n";Expected="ZoneFPV : 1`nOtherMod : 1`n"}
)
foreach($case in $orderCases){
    $actual=Get-ZoneFpvEnabledModList $case.Text
    if($actual -cne $case.Expected){throw ('Incorrect mods.txt transformation: '+$case.Name)}
    if((Get-ZoneFpvEnabledModList $actual) -cne $actual){throw ('Non-idempotent mods.txt transformation: '+$case.Name)}
    if([regex]::Matches($actual,'(?i)(?:^|\r\n|\r|\n)[ \t]*ZoneFPV[ \t]*:').Count -ne 1){throw ('Duplicate/missing active entry: '+$case.Name)}
}
Write-Output 'PASS 12 mods.txt cases: above built-in comments/Keybinds, migration, deduplication, inline comments, original other-mod order, line endings and idempotence'
$fixture=Join-Path $project ('build\installer-fixture-'+[guid]::NewGuid().ToString('N'))
$win64=Join-Path $fixture 'Stalker2\Binaries\Win64'
$runtime=Join-Path $win64 'ue4ss'
$mod=Join-Path $runtime 'Mods\ZoneFPV'
$pakDirectory=Join-Path $fixture 'Stalker2\Content\Paks\~mods'
$armamentName='ZoneFPV_Armament_P.pak'
$armamentSource=Join-Path $project ('packages\'+$armamentName)
$armamentTarget=Join-Path $pakDirectory $armamentName
$unrelatedPak=Join-Path $pakDirectory 'OtherUserMod_P.pak'
$basePak=Join-Path $fixture 'Stalker2\Content\Paks\pakchunk-fixture.pak'
New-Item -ItemType Directory -Path $mod -Force | Out-Null
New-Item -ItemType Directory -Path $pakDirectory -Force | Out-Null
$previousArmament=[Text.Encoding]::UTF8.GetBytes('previous armament fixture '+[guid]::NewGuid().ToString('N'))
[IO.File]::WriteAllBytes($armamentTarget,$previousArmament)
[IO.File]::WriteAllText($unrelatedPak,'unrelated mod PAK bytes')
[IO.File]::WriteAllText($basePak,'base game PAK bytes')
[IO.File]::WriteAllText((Join-Path $win64 'Stalker2-Win64-Shipping.exe'),'fixture only - not executable')
[IO.File]::WriteAllText((Join-Path $runtime 'UE4SS.dll'),'fixture only')
$runtimeConfig="[General]`r`nDefaultExecuteInGameThreadMethod = ProcessEvent`r`nUseCache = 1`r`n[Hooks]`r`nHookEngineTick = 1`r`nHookUObjectProcessEvent = 1`r`nHookLocalPlayerExec = 0`r`n"
[IO.File]::WriteAllText((Join-Path $runtime 'UE4SS-settings.ini'),$runtimeConfig)
$unicodeModName=-join (@(0x041c,0x043e,0x0434) | ForEach-Object {[char]$_})
[IO.File]::WriteAllText((Join-Path $runtime 'Mods\mods.txt'),"OtherMod : 1`r`n$unicodeModName : 1`r`n`r`n$warning`r`nKeybinds : 1`r`nZoneFPV : 0`r`nZoneFPV : 1`r`n",[Text.UTF8Encoding]::new($false))
$preferences=@{'calibration-123.lua'='custom';'calibration.lua'='legacy';'bindings.txt'='117 119 120';'osd-layout.txt'='keep-layout';'controller.txt'='123';'experiment-settings.txt'='1 3 1 1 1 1 0 1 1 1';'impact-settings.txt'='0.5';'signal-settings.txt'='1 1500';'flight-settings.txt'='2 25';'world-distance.txt'='6';'weapon-settings.txt'='1 2 2.25 1 0';'battery-settings.txt'='1 1 2250 6'}
foreach($name in $preferences.Keys){[IO.File]::WriteAllText((Join-Path $mod $name),$preferences[$name])}
$preferences['native-combat-status.txt']='preserve live native diagnostics'
$preferences['native-visual-status.txt']='preserve live effect diagnostics'
$preferences['native-achievements-status.txt']='preserve prior achievement initialization diagnostics'
$preferences['native-achievements-check-status.txt']='preserve prior active manager diagnostics'
$preferences['native-achievements-manager.txt']='preserve own prior manager request'
foreach($name in @('native-combat-status.txt','native-visual-status.txt','native-achievements-status.txt','native-achievements-check-status.txt','native-achievements-manager.txt')){
    [IO.File]::WriteAllText((Join-Path $mod $name),$preferences[$name])
}
$retired=@('outdoor_weather.lua','cnpp_probe.lua','effect_diagnostic.lua','mutant_diagnostic.lua','terrain_guard.lua')
New-Item -ItemType Directory -Path (Join-Path $mod 'Scripts') -Force | Out-Null
foreach($name in $retired){[IO.File]::WriteAllText((Join-Path $mod ('Scripts\'+$name)),'retired fixture')}
[IO.File]::WriteAllText((Join-Path $mod 'Scripts\OtherUserScript.lua'),'keep-other-script')
[IO.File]::WriteAllText((Join-Path $mod 'cnpp-probe.enabled'),'1')
[IO.File]::WriteAllText((Join-Path $mod 'cnpp-probe.txt'),'keep-report')
& (Join-Path $project 'Install-Mod.ps1') -GameRoot $fixture
$firstModList=[IO.File]::ReadAllText((Join-Path $runtime 'Mods\mods.txt'))
& (Join-Path $project 'Install-Mod.ps1') -GameRoot $fixture
if((Get-TestFileHash -LiteralPath $armamentTarget).Hash -ne (Get-TestFileHash -LiteralPath $armamentSource).Hash){throw 'Required armament PAK not deployed or verified'}
if([IO.File]::ReadAllText($unrelatedPak) -ne 'unrelated mod PAK bytes' -or [IO.File]::ReadAllText($basePak) -ne 'base game PAK bytes'){throw 'Unrelated PAK changed'}
$preservedArmamentBackup=$false
foreach($backupPak in Get-ChildItem -LiteralPath (Join-Path $project 'backups') -Filter $armamentName -File -Recurse){
    if([Convert]::ToBase64String([IO.File]::ReadAllBytes($backupPak.FullName)) -eq [Convert]::ToBase64String($previousArmament)){
        if(!(Test-Path -LiteralPath (Join-Path $backupPak.DirectoryName 'ZoneFPV'))){throw 'PAK backup must accompany its previous Lua mod backup'}
        $preservedArmamentBackup=$true;break
    }
}
if(!$preservedArmamentBackup){throw 'Previous armament PAK was not backed up'}
Write-Output 'PASS armament PAK repeated installation, exact old-package backup and unrelated/base PAK preservation'
foreach($name in $preferences.Keys){if([IO.File]::ReadAllText((Join-Path $mod $name)) -ne $preferences[$name]){throw "Preference overwritten: $name"}}
$text=[IO.File]::ReadAllText((Join-Path $runtime 'Mods\mods.txt'))
if($text -notmatch 'OtherMod : 1' -or ([regex]::Matches($text,'ZoneFPV : 1')).Count -ne 1){throw 'mods.txt corruption'}
if(!$text.Contains($unicodeModName+' : 1')){throw 'Unrelated UTF-8 mod name corrupted'}
if($text -cne $firstModList -or $text.IndexOf('ZoneFPV : 1') -ge $text.IndexOf($warning) -or $text.IndexOf($warning) -ge $text.IndexOf('Keybinds : 1')){throw 'Installer must migrate and keep ZoneFPV above the built-in warning and Keybinds'}
if(!$text.StartsWith("OtherMod : 1`r`n$unicodeModName : 1`r`n")){throw 'Other mod ordering changed'}
Write-Output 'PASS actual repeated fixture installation migrates duplicate misplaced entries above built-in warning/Keybinds without changing other-mod order'
if([IO.File]::ReadAllText((Join-Path $runtime 'UE4SS.dll')) -ne 'fixture only'){throw 'Runtime overwritten'}
$safeRuntime=[IO.File]::ReadAllText((Join-Path $runtime 'UE4SS-settings.ini'))
if($safeRuntime -cne $runtimeConfig){throw 'Installer changed user runtime configuration'}
Write-Output 'PASS exact user runtime dispatch/hooks and runtime DLL preserved'
foreach($name in $retired){if(Test-Path -LiteralPath (Join-Path $mod ('Scripts\'+$name))){throw "Retired script still installed: $name"}}
if(Test-Path -LiteralPath (Join-Path $mod 'cnpp-probe.enabled')){throw 'Retired probe switch still enabled'}
if([IO.File]::ReadAllText((Join-Path $mod 'cnpp-probe.txt')) -ne 'keep-report'){throw 'Captured report overwritten'}
if([IO.File]::ReadAllText((Join-Path $mod 'Scripts\OtherUserScript.lua')) -ne 'keep-other-script'){throw 'Unrelated script changed'}
Write-Output 'PASS installer repeatability, preference preservation, other mods/runtime preserved, deployed hashes verified'
Write-Output 'PASS BOM-less UTF-8 mods.txt preserves unrelated Cyrillic mod name'
Write-Output 'PASS retired experiments removed; unrelated script and captured reports preserved'
function Get-TreeHashes([string]$Folder){
    $hashes=@{}
    if(Test-Path -LiteralPath $Folder){
        foreach($file in Get-ChildItem -LiteralPath $Folder -File -Recurse){
            $relative=$file.FullName.Substring($Folder.Length+1)
            $hashes[$relative]=(Get-TestFileHash -LiteralPath $file.FullName).Hash
        }
    }
    return $hashes
}
function Test-InstallRollback([string]$Fault,[switch]$NewInstall,[switch]$EmptyList){
    $faultFixture=Join-Path $project ('build\installer-fault-fixture-'+[guid]::NewGuid().ToString('N'))
    $faultWin64=Join-Path $faultFixture 'Stalker2\Binaries\Win64'
    $faultRuntime=Join-Path $faultWin64 'ue4ss'
    $faultMod=Join-Path $faultRuntime 'Mods\ZoneFPV'
    $faultList=Join-Path $faultRuntime 'Mods\mods.txt'
    $faultPakDirectory=Join-Path $faultFixture 'Stalker2\Content\Paks\~mods'
    $faultArmament=Join-Path $faultPakDirectory $armamentName
    $faultOtherPak=Join-Path $faultPakDirectory 'OtherUserMod_P.pak'
    $faultBasePak=Join-Path $faultFixture 'Stalker2\Content\Paks\pakchunk-fixture.pak'
    New-Item -ItemType Directory -Path (Join-Path $faultRuntime 'Mods') -Force | Out-Null
    New-Item -ItemType Directory -Path $faultPakDirectory -Force | Out-Null
    [IO.File]::WriteAllBytes($faultOtherPak,[byte[]]@(0,17,255,29))
    [IO.File]::WriteAllBytes($faultBasePak,[byte[]]@(255,127,0,255))
    if(!$NewInstall){[IO.File]::WriteAllBytes($faultArmament,[byte[]]@(0,1,255,239,27,35))}
    $beforeArmament=if(Test-Path -LiteralPath $faultArmament){[Convert]::ToBase64String([IO.File]::ReadAllBytes($faultArmament))}else{$null}
    $beforeOtherPak=[Convert]::ToBase64String([IO.File]::ReadAllBytes($faultOtherPak))
    $beforeBasePak=[Convert]::ToBase64String([IO.File]::ReadAllBytes($faultBasePak))
    [IO.File]::WriteAllText((Join-Path $faultWin64 'Stalker2-Win64-Shipping.exe'),'fixture only')
    [IO.File]::WriteAllText((Join-Path $faultRuntime 'UE4SS.dll'),'runtime must remain unchanged')
    $faultSettings=Join-Path $faultRuntime 'UE4SS-settings.ini'
    if(!$NewInstall){[IO.File]::WriteAllText($faultSettings,$runtimeConfig,[Text.UTF8Encoding]::new($true))}
    $beforeSettings=if(Test-Path -LiteralPath $faultSettings){[Convert]::ToBase64String([IO.File]::ReadAllBytes($faultSettings))}else{$null}
    if(!$NewInstall){
        New-Item -ItemType Directory -Path (Join-Path $faultMod 'Scripts'),(Join-Path $faultMod 'fonts') -Force | Out-Null
        foreach($name in @('Scripts\main.lua','Scripts\outdoor_weather.lua','fonts\README.txt','controller.txt','calibration-123.lua','user-report.txt','cnpp-probe.enabled')){
            [IO.File]::WriteAllText((Join-Path $faultMod $name),'previous bytes: '+$name)
        }
        [IO.File]::WriteAllText($faultList,$(if($EmptyList){''}else{"$unicodeModName : 1`r`n$warning`r`nKeybinds : 1`r`nZoneFPV : 0`r`n"}),[Text.UTF8Encoding]::new($false))
    }
    $pak=Join-Path $faultFixture 'Stalker2\Content\Paks\~mods\ZoneFPV_PlayerScent_P.pak'
    if($Fault -eq 'Retirement'){
        New-Item -ItemType Directory -Path (Split-Path $pak -Parent) -Force | Out-Null
        [IO.File]::WriteAllText($pak,'previous scent package bytes')
    }
    $beforeHashes=Get-TreeHashes $faultMod
    $beforeList=if(Test-Path -LiteralPath $faultList){[Convert]::ToBase64String([IO.File]::ReadAllBytes($faultList))}else{$null}
    $global:zoneFpvTestFaultEnabled=$true
    $global:zoneFpvTestFaultMode=$Fault
    $global:zoneFpvTestFailedCopy=Join-Path $project 'mod\Scripts\main.lua'
    $global:zoneFpvTestFailedHash=Join-Path $faultMod 'fonts\README.txt'
    $global:zoneFpvTestFailedRetirement=Join-Path $faultMod 'Scripts\outdoor_weather.lua'
    $global:zoneFpvTestFailedArmamentSource=$armamentSource
    $global:zoneFpvTestFailedArmamentTarget=$faultArmament
    function global:Copy-Item {
        [CmdletBinding()]param([string[]]$LiteralPath,[string]$Destination,[switch]$Recurse,[switch]$Force)
        if($global:zoneFpvTestFaultEnabled -and $global:zoneFpvTestFaultMode -eq 'Copy' -and $LiteralPath[0] -eq $global:zoneFpvTestFailedCopy){$global:zoneFpvTestFaultEnabled=$false;throw 'Injected installer fault.'}
        if($global:zoneFpvTestFaultEnabled -and $global:zoneFpvTestFaultMode -eq 'PakCopy' -and $LiteralPath[0] -eq $global:zoneFpvTestFailedArmamentSource){
            [IO.File]::WriteAllBytes($global:zoneFpvTestFailedArmamentTarget,[byte[]]@(66,82,79,75,69,78))
            $global:zoneFpvTestFaultEnabled=$false;throw 'Injected installer fault.'
        }
        if($global:zoneFpvTestFaultEnabled -and $global:zoneFpvTestFaultMode -eq 'Hash' -and $Destination -eq $global:zoneFpvTestFailedHash){
            [IO.File]::WriteAllText($Destination,'corrupt installed runtime fixture')
            $global:zoneFpvTestFaultEnabled=$false;return
        }
        if($global:zoneFpvTestFaultEnabled -and $global:zoneFpvTestFaultMode -eq 'PakHash' -and $Destination -eq $global:zoneFpvTestFailedArmamentTarget){
            [IO.File]::WriteAllText($Destination,'corrupt installed armament fixture')
            $global:zoneFpvTestFaultEnabled=$false;return
        }
        Microsoft.PowerShell.Management\Copy-Item @PSBoundParameters
    }
    function global:Remove-Item {
        [CmdletBinding()]param([string]$LiteralPath,[string]$Algorithm)
        if($global:zoneFpvTestFaultEnabled -and $global:zoneFpvTestFaultMode -eq 'Retirement' -and $LiteralPath -eq $global:zoneFpvTestFailedRetirement){$global:zoneFpvTestFaultEnabled=$false;throw 'Injected installer fault.'}
        Microsoft.PowerShell.Management\Remove-Item @PSBoundParameters
    }
    $failure=$null
    try {& (Join-Path $project 'Install-Mod.ps1') -GameRoot $faultFixture} catch {$failure=$_.Exception.Message}
    finally {foreach($command in @('Copy-Item','Remove-Item')){Microsoft.PowerShell.Management\Remove-Item -LiteralPath ('Function:\'+$command)}}
    $expectedFailure=if($Fault -eq 'PakHash'){'Installed companion mismatch: ZoneFPV_Armament_P.pak'}elseif($Fault -eq 'Hash'){'Installed file mismatch: fonts/README.txt'}else{'Injected installer fault.'}
    if($failure -ne $expectedFailure -or $global:zoneFpvTestFaultEnabled){throw "Expected fault was not preserved ($Fault, new=$NewInstall): $failure"}
    $afterHashes=Get-TreeHashes $faultMod
    if($afterHashes.Count -ne $beforeHashes.Count){throw 'Rollback changed the mod file set.'}
    foreach($name in $beforeHashes.Keys){if($afterHashes[$name] -ne $beforeHashes[$name]){throw "Rollback changed mod bytes: $name"}}
    if($NewInstall){if(Test-Path -LiteralPath $faultMod){throw 'Failed new install left a partial mod.'}}
    if($null -eq $beforeList){if(Test-Path -LiteralPath $faultList){throw 'Rollback left a new mods.txt.'}}
    elseif([Convert]::ToBase64String([IO.File]::ReadAllBytes($faultList)) -ne $beforeList){throw 'Rollback changed mods.txt bytes.'}
    if([IO.File]::ReadAllText((Join-Path $faultRuntime 'UE4SS.dll')) -ne 'runtime must remain unchanged'){throw 'Rollback changed runtime.'}
    if($null -eq $beforeSettings){if(Test-Path -LiteralPath $faultSettings){throw 'Rollback left newly created runtime settings'}}
    elseif([Convert]::ToBase64String([IO.File]::ReadAllBytes($faultSettings)) -ne $beforeSettings){throw 'Rollback changed original runtime settings bytes'}
    if($Fault -eq 'Retirement' -and [IO.File]::ReadAllText($pak) -ne 'previous scent package bytes'){throw 'Rollback did not restore the scent package.'}
    if($null -eq $beforeArmament){if(Test-Path -LiteralPath $faultArmament){throw 'Rollback left newly created armament PAK'}}
    elseif([Convert]::ToBase64String([IO.File]::ReadAllBytes($faultArmament)) -ne $beforeArmament){throw 'Rollback changed original armament PAK bytes'}
    if([Convert]::ToBase64String([IO.File]::ReadAllBytes($faultOtherPak)) -ne $beforeOtherPak -or [Convert]::ToBase64String([IO.File]::ReadAllBytes($faultBasePak)) -ne $beforeBasePak){throw 'Rollback changed unrelated PAK bytes'}
}
Test-InstallRollback -Fault Copy
Test-InstallRollback -Fault Hash -NewInstall
Test-InstallRollback -Fault Hash -EmptyList
Test-InstallRollback -Fault Retirement
Test-InstallRollback -Fault PakCopy
Test-InstallRollback -Fault PakCopy -NewInstall
Test-InstallRollback -Fault PakHash
Test-InstallRollback -Fault PakHash -NewInstall
Write-Output 'PASS copy/verification/retirement rollback: exact previous files and mods.txt, absent new install, empty list, armament and retired scent PAKs'
# A release missing one thermal container must reject before any game mutation.
$missingRelease=Join-Path $project ('build\installer-missing-pak-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $missingRelease -Force | Out-Null
foreach($name in @('Install-Mod.ps1','Release-Payload.ps1','Release-Payload.json','mod','packages')){Copy-Item -LiteralPath (Join-Path $project $name) -Destination $missingRelease -Recurse}
Remove-Item -LiteralPath (Join-Path $missingRelease 'packages\ZoneFPVThermalStalker2-Windows-NewContent.utoc')
$beforePreflight=Get-TreeHashes $fixture
$preflightFailure=$null
try {& (Join-Path $missingRelease 'Install-Mod.ps1') -GameRoot $fixture}catch{$preflightFailure=$_.Exception.Message}
if(!$preflightFailure){throw 'Missing-package release did not fail preflight'}
$afterPreflight=Get-TreeHashes $fixture
if($beforePreflight.Count -ne $afterPreflight.Count){throw 'Missing-container preflight changed game file set'}
foreach($name in $beforePreflight.Keys){if($beforePreflight[$name] -ne $afterPreflight[$name]){throw "Missing-container preflight changed bytes: $name"}}
Write-Output 'PASS missing required thermal container rejected before any game/runtime/mod mutation'
# Fixtures remain under the supplied release directory for inspection.
