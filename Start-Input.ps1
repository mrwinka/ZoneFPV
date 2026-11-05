param([string]$GameRoot,[int]$Device=-1,[switch]$CheckOnly)
$ErrorActionPreference='Stop'
function Test-GameRoot([string]$Path){
    if([string]::IsNullOrWhiteSpace($Path)){return $false}
    try {
        return [bool](Test-Path -LiteralPath (Join-Path $Path 'Stalker2\Binaries\Win64\Stalker2-Win64-Shipping.exe') -PathType Leaf -ErrorAction Stop)
    } catch {return $false}
}
function Find-GameRoots {
    $libraries=[System.Collections.Generic.List[string]]::new()
    $steam=(Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    if($steam){
        $libraries.Add($steam)
        try {
            $vdf=Join-Path $steam 'steamapps\libraryfolders.vdf'
            if(Test-Path -LiteralPath $vdf -PathType Leaf -ErrorAction Stop){
                foreach($match in [regex]::Matches([IO.File]::ReadAllText($vdf),'"path"\s+"([^"]+)"')){$libraries.Add($match.Groups[1].Value.Replace('\\','\'))}
            }
        } catch {Write-Verbose 'Steam library list is unavailable; manual game-folder selection remains available.'}
    }
    foreach($library in $libraries | Select-Object -Unique){
        try {
            # Steam can retain libraries from disconnected or removed drives.
            if(!(Test-Path -LiteralPath $library -PathType Container -ErrorAction Stop)){continue}
            $path=Join-Path $library 'steamapps\common\S.T.A.L.K.E.R. 2 Heart of Chornobyl'
            if(Test-GameRoot $path){$path}
        } catch {Write-Verbose 'Skipping an unavailable Steam library.'}
    }
}
if(!$GameRoot){
    $found=@(Find-GameRoots)
    if($found.Count -ne 1){throw 'Pass -GameRoot with the STALKER 2 folder (automatic detection found zero or multiple installations).'}
    $GameRoot=$found[0]
}
if(!(Test-GameRoot $GameRoot)){throw 'Invalid STALKER 2 installation folder.'}
$GameRoot=(Resolve-Path -LiteralPath $GameRoot).Path
$target=Join-Path $GameRoot 'Stalker2\Binaries\Win64\ue4ss\Mods\ZoneFPV'
$exe=Join-Path $target 'ZoneFPVInput.exe'
if(!(Test-Path -LiteralPath $exe)){throw 'Install the mod first.'}
if($CheckOnly){Write-Output ('Ready: '+$GameRoot+' (input helper present; no process started).');return}
if(Get-Process ZoneFPVInput -ErrorAction SilentlyContinue){throw 'Input bridge already running.'}
$arguments=@('--device',"$Device")
$p=Start-Process -FilePath $exe -ArgumentList $arguments -WorkingDirectory $target -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $target 'input-bridge.log') -RedirectStandardError (Join-Path $target 'input-bridge-error.log')
Start-Sleep -Milliseconds 500
if($p.HasExited){throw "Input bridge exited. Read input-bridge-error.log in $target"}
Write-Host "Radio input running. PID: $($p.Id). After playing: Stop-Process -Id $($p.Id)"
