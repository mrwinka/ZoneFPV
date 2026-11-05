param([Parameter(Mandatory=$true)][string]$GameRoot)
$ErrorActionPreference='Stop'
function Assert-ChildPath([string]$Path,[string]$Parent,[string]$Leaf){
    $absolute=[IO.Path]::GetFullPath($Path)
    if([IO.Path]::GetDirectoryName($absolute) -ne [IO.Path]::GetFullPath($Parent) -or ($Leaf -and [IO.Path]::GetFileName($absolute) -ne $Leaf)){throw 'Unexpected installer path.'}
    return $absolute
}
function Get-ZoneFpvEnabledModList([string]$Text){
    # UE4SS's built-in Keybinds must remain after user mods. Older installers
    # appended after its warning; migrate that entry instead of appending again.
    $newline=[regex]::Match($Text,'\r\n|\r|\n').Value
    if(!$newline){$newline="`r`n"}
    $lines=[System.Collections.Generic.List[string]]::new()
    $firstEntry=-1
    $entryComment=''
    foreach($line in [regex]::Matches($Text,'[^\r\n]*(?:\r\n|\r|\n|$)')){
        if(!$line.Length){continue}
        $ending=[regex]::Match($line.Value,'(?:\r\n|\r|\n)$').Value
        $content=$line.Value.Substring(0,$line.Length-$ending.Length)
        if($content -match '^(?<indent>[ \t]*)ZoneFPV[ \t]*:[^;#]*(?<comment>[;#].*)?$'){
            if($firstEntry -lt 0){
                $firstEntry=$lines.Count
                if($Matches.comment){$entryComment=' '+$Matches.comment}
            } elseif($Matches.comment){
                # Keep explanations attached to duplicate entries as comments.
                $lines.Add($Matches.indent+$Matches.comment+$ending)
            }
            continue
        }
        $lines.Add($line.Value)
    }
    $anchor=$lines.Count
    for($i=0;$i -lt $lines.Count;$i++){
        if($lines[$i] -match '^[ \t]*(?:Keybinds[ \t]*:|[;#][ \t]*Built[- ]in\b.*\b(?:keybinds|mods)\b)'){
            $anchor=$i
            # Keep the built-in warning and its neighbouring comment lines
            # together. No existing comment or other mod is reordered.
            while($anchor -gt 0 -and $lines[$anchor-1] -match '^[ \t]*(?:[;#][^\r\n]*)?(?:\r\n|\r|\n)?$'){$anchor--}
            break
        }
    }
    $insertAt=$anchor
    if($firstEntry -ge 0 -and $firstEntry -lt $insertAt){$insertAt=$firstEntry}
    $entryEnding=$newline
    if($insertAt -eq $lines.Count){
        if($lines.Count -gt 0 -and $lines[$lines.Count-1] -notmatch '(?:\r\n|\r|\n)$'){$lines[$lines.Count-1]+=$newline}
        # Preserve a nonempty file's original final-newline convention.
        if($Text.Length -gt 0 -and $Text -notmatch '(?:\r\n|\r|\n)$'){$entryEnding=''}
    }
    $lines.Insert($insertAt,'ZoneFPV : 1'+$entryComment+$entryEnding)
    return $lines -join ''
}
# Validate the complete, hash-pinned release before stopping helpers or changing files.
. (Join-Path $PSScriptRoot 'Release-Payload.ps1')
$release=Get-ZoneFpvReleasePayload $PSScriptRoot
if(Get-Process -Name @('Stalker2','Stalker2-Win64-Shipping','Stalker2-WinGDK-Shipping') -ErrorAction SilentlyContinue){throw 'Close the game first.'}
$GameRoot=(Resolve-Path -LiteralPath $GameRoot).Path
if(!(Test-Path -LiteralPath (Join-Path $GameRoot 'Stalker2\Binaries\Win64\Stalker2-Win64-Shipping.exe'))){throw 'Invalid STALKER 2 installation folder.'}
$runtime=Join-Path $GameRoot 'Stalker2\Binaries\Win64\ue4ss'
if(!(Test-Path -LiteralPath (Join-Path $runtime 'UE4SS.dll'))){throw 'Install and verify a compatible UE4SS runtime first.'}
Assert-ZoneFpvRuntimeRequirements $runtime
# UE4SS belongs to the user's runtime. Preserve its configured scheduler/hooks.
$runtimeSettings=Join-Path $runtime 'UE4SS-settings.ini'
$settingsExisted=Test-Path -LiteralPath $runtimeSettings
[byte[]]$settingsBytes=@()
if($settingsExisted){$settingsBytes=[IO.File]::ReadAllBytes($runtimeSettings)}
$mods=[IO.Path]::GetFullPath((Join-Path $runtime 'Mods'))
$target=Assert-ChildPath (Join-Path $mods 'ZoneFPV') $mods 'ZoneFPV'
$list=Assert-ChildPath (Join-Path $mods 'mods.txt') $mods 'mods.txt'
$backupRoot=Assert-ChildPath (Join-Path $PSScriptRoot 'backups') $PSScriptRoot 'backups'
$packageDirectory=[IO.Path]::GetFullPath((Join-Path $GameRoot 'Stalker2\Content\Paks\~mods'))
$companions=@(foreach($entry in $release.Packages){
    $destination=Assert-ChildPath (Join-Path $packageDirectory $entry.Name) $packageDirectory $entry.Name
    $existed=Test-Path -LiteralPath $destination -PathType Leaf
    [byte[]]$previous=@()
    if($existed){$previous=[IO.File]::ReadAllBytes($destination)}
    [pscustomobject]@{Name=$entry.Name;Source=$entry.Source;Target=$destination;Hash=$entry.Hash;Existed=$existed;Previous=$previous;Changed=$false}
})
$targetExisted=Test-Path -LiteralPath $target
$listExisted=Test-Path -LiteralPath $list
[byte[]]$listBytes=@()
if($listExisted){$listBytes=[IO.File]::ReadAllBytes($list)}
$bridgePath=Join-Path $target 'ZoneFPVInput.exe'
Get-Process ZoneFPVInput -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $bridgePath } | Stop-Process
if($targetExisted -or @($companions | Where-Object Existed).Count){
    $backup=Assert-ChildPath (Join-Path $backupRoot ('ZoneFPV-'+(Get-Date -Format 'yyyyMMdd-HHmmss-fff')+'-'+[guid]::NewGuid().ToString('N').Substring(0,6))) $backupRoot ''
    New-Item -ItemType Directory -Path $backup -Force | Out-Null
    if($targetExisted){
        Copy-Item -LiteralPath $target -Destination $backup -Recurse
        $previousTarget=Assert-ChildPath (Join-Path $backup 'ZoneFPV') $backup 'ZoneFPV'
    }
    foreach($entry in $companions){
        if($entry.Existed){[IO.File]::WriteAllBytes((Assert-ChildPath (Join-Path $backup $entry.Name) $backup $entry.Name),$entry.Previous)}
    }
    if($settingsExisted){[IO.File]::WriteAllBytes((Join-Path $backup 'UE4SS-settings.ini'),$settingsBytes)}
}
$scentMoved=$false
$failedTarget=$null
try {
New-Item -ItemType Directory -Path $target -Force | Out-Null
foreach($entry in $release.Runtime){
    $destination=Join-Path $target $entry.Relative
    New-Item -ItemType Directory -Path (Split-Path $destination -Parent) -Force | Out-Null
    Copy-Item -LiteralPath $entry.Source -Destination $destination -Force
}
$text=if(Test-Path -LiteralPath $list){[IO.File]::ReadAllText($list)}else{''}
$text=Get-ZoneFpvEnabledModList $text
[IO.File]::WriteAllText($list,$text,[Text.UTF8Encoding]::new($false))
foreach($entry in $release.Runtime){
    if((Get-ZoneFpvFileSha256 (Join-Path $target $entry.Relative)) -ne $entry.Hash){throw ("Installed file mismatch: "+$entry.Relative)}
}
# Install the whole named thermal container set, plus the armament archive.
# Other game/mod packages are never enumerated for replacement.
New-Item -ItemType Directory -Path $packageDirectory -Force | Out-Null
foreach($entry in $companions){
    $entry.Changed=$true # Copy can write partial bytes before throwing.
    Copy-Item -LiteralPath $entry.Source -Destination $entry.Target -Force
    if((Get-ZoneFpvFileSha256 $entry.Target) -ne $entry.Hash){throw ('Installed companion mismatch: '+$entry.Name)}
}

# Retire the failed scent experiment without touching other mods/base archives.
$packageTarget=Assert-ChildPath (Join-Path $packageDirectory 'ZoneFPV_PlayerScent_P.pak') $packageDirectory 'ZoneFPV_PlayerScent_P.pak'
if(Test-Path -LiteralPath $packageTarget){
    $retiredDirectory=$backupRoot
    New-Item -ItemType Directory -Path $retiredDirectory -Force | Out-Null
    $retiredPackage=Assert-ChildPath (Join-Path $retiredDirectory ('retired-player-scent-'+[guid]::NewGuid().ToString('N')+'.pak')) $retiredDirectory ''
    Move-Item -LiteralPath $packageTarget -Destination $retiredPackage
    $scentMoved=$true
    Write-Output 'Removed experimental scent PAK from game; retained backup.'
}

foreach($retiredName in @('camera_streaming.lua','draw_distance.lua','streaming.lua','player_scent.lua','region_lighting.lua','region_diagnostic.lua','outdoor_weather.lua','cnpp_probe.lua','effect_diagnostic.lua','mutant_diagnostic.lua','terrain_guard.lua')){
    $retiredFile=Join-Path $target ('Scripts\'+$retiredName)
    if(Test-Path -LiteralPath $retiredFile){Remove-Item -LiteralPath $retiredFile}
}

# Retire the CNPP probe switch; preserve existing captured reports/settings.
$probeMarker=Join-Path $target 'cnpp-probe.enabled'
if(Test-Path -LiteralPath $probeMarker){Remove-Item -LiteralPath $probeMarker}
Write-Host "Mod copied to $target. Runtime compatibility still requires in-game verification."
Write-Output 'All four named companion containers copied and hash verified.'
Write-Output 'UE4SS runtime settings and hooks preserved.'
} catch {
    $installationError=$_
    $rollbackErrors=[System.Collections.Generic.List[string]]::new()
    try {
        if(Test-Path -LiteralPath $target){
            $checkedTarget=Assert-ChildPath (Resolve-Path -LiteralPath $target).Path $mods 'ZoneFPV'
            # Directory moves must stay on the game's drive. Keep failed files
            # outside Mods so UE4SS cannot discover them as another Lua mod.
            $failedTarget=Assert-ChildPath (Join-Path $runtime ('ZoneFPV-failed-install-'+[guid]::NewGuid().ToString('N'))) $runtime ''
            Move-Item -LiteralPath $checkedTarget -Destination $failedTarget
        }
        if($targetExisted){
            $checkedBackup=Assert-ChildPath (Resolve-Path -LiteralPath $previousTarget).Path $backup 'ZoneFPV'
            Copy-Item -LiteralPath $checkedBackup -Destination $target -Recurse
        }
    } catch {$rollbackErrors.Add('Mod files: '+$_.Exception.Message)}
    try {
        if($listExisted){[IO.File]::WriteAllBytes($list,$listBytes)}
        elseif(Test-Path -LiteralPath $list){Remove-Item -LiteralPath $list}
    } catch {$rollbackErrors.Add('mods.txt: '+$_.Exception.Message)}
    foreach($entry in $companions){
        try {
            if($entry.Changed){
                $checkedPackage=Assert-ChildPath $entry.Target $packageDirectory $entry.Name
                if($entry.Existed){[IO.File]::WriteAllBytes($checkedPackage,$entry.Previous)}
                elseif(Test-Path -LiteralPath $checkedPackage){Remove-Item -LiteralPath $checkedPackage}
            }
        } catch {$rollbackErrors.Add($entry.Name+': '+$_.Exception.Message)}
    }
    try {
        if($scentMoved){Move-Item -LiteralPath $retiredPackage -Destination $packageTarget}
    } catch {$rollbackErrors.Add('Retired scent package: '+$_.Exception.Message)}
    if($rollbackErrors.Count){Write-Warning ('Installation failed; rollback also needs attention: '+($rollbackErrors -join '; '))}
    elseif($failedTarget){Write-Warning "Installation failed; previous mod files, companion containers and mods.txt were restored. Partial files retained at $failedTarget."}
    else {Write-Warning 'Installation failed; previous mod files, companion containers and mods.txt were restored.'}
    throw $installationError
}
