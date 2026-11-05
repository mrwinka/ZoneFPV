function Get-ZoneFpvFileSha256([string]$LiteralPath){
    # Windows PowerShell launched by another PowerShell version can inherit a
    # PSModulePath where the optional Get-FileHash script function is absent.
    # Use the .NET cryptographic primitive directly; no module/profile import.
    $stream=$null;$sha=$null
    try {
        $stream=[IO.File]::Open([IO.Path]::GetFullPath($LiteralPath),[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
        $sha=[Security.Cryptography.SHA256]::Create()
        return [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','').ToLowerInvariant()
    } finally {
        if($sha){$sha.Dispose()}
        if($stream){$stream.Dispose()}
    }
}

function Get-ZoneFpvReleasePayload([string]$ReleaseRoot){
    # Integrity/coherence check, not a digital signature or game-version proof.
    # This runs before the installer stops a helper or mutates any game file.
    $root=[IO.Path]::GetFullPath($ReleaseRoot).TrimEnd([IO.Path]::DirectorySeparatorChar,[IO.Path]::AltDirectorySeparatorChar)
    $manifestPath=Join-Path $root 'Release-Payload.json'
    if(!(Test-Path -LiteralPath $manifestPath -PathType Leaf)){throw 'Release-Payload.json is missing. Extract the complete matching release; no game files were changed.'}
    if((Get-Item -LiteralPath $manifestPath).Length -gt 524288){throw 'Release payload manifest exceeds limit.'}
    $manifest=[IO.File]::ReadAllText($manifestPath) | ConvertFrom-Json
    if($manifest.schema -ne 1 -or $manifest.release -isnot [string] -or [string]::IsNullOrWhiteSpace($manifest.release) -or @($manifest.files).Count -lt 8 -or @($manifest.files).Count -gt 1024){throw 'Invalid release payload manifest.'}
    $packageNames=@('ZoneFPV_Armament_P.pak','ZoneFPVThermalStalker2-Windows-NewContent.pak','ZoneFPVThermalStalker2-Windows-NewContent.ucas','ZoneFPVThermalStalker2-Windows-NewContent.utoc')
    $required=@('mod/Scripts/main.lua','mod/Start-Bridge.ps1','mod/ZoneFPVInput.exe','mod/ZoneFPVNative.dll','mod/ZoneFPVSensory.dll')+@($packageNames | ForEach-Object {'packages/'+$_})
    $seen=@{}
    $runtime=[System.Collections.Generic.List[object]]::new()
    $packages=[System.Collections.Generic.List[object]]::new()
    foreach($entry in $manifest.files){
        $relative=$entry.path
        if($relative -isnot [string] -or $relative -cnotmatch '^(?:mod|packages)/[A-Za-z0-9_./-]+$' -or $relative.Contains('//') -or @($relative.Split('/') | Where-Object {$_ -eq '.' -or $_ -eq '..' -or $_.EndsWith('.')} ).Count){throw 'Unsafe release payload path.'}
        if($entry.sha256 -isnot [string] -or $entry.sha256 -notmatch '^[a-fA-F0-9]{64}$' -or $seen.ContainsKey($relative)){throw ('Duplicate/invalid release payload entry: '+$relative)}
        $seen[$relative]=$true
        if($relative.StartsWith('mod/')){
            if($relative -cnotmatch '^mod/(?:Scripts/[A-Za-z0-9_-]+\.lua|Scripts/aircraft_profile_fields\.inc|fonts/[A-Za-z0-9_.-]+|fonts/font-previews/font-[0-7]\.png|icons/[A-Za-z0-9_/-]+\.(?:png|mask)|icons/binoculars/provenance\.json|LICENSE-MinHook\.txt|Start-Bridge\.ps1|ZoneFPVInput\.exe|ZoneFPVNative\.dll|ZoneFPVSensory\.dll)$'){throw ('Unexpected runtime payload: '+$relative)}
        } elseif($packageNames -cnotcontains $relative.Substring(9)){throw ('Unexpected companion payload: '+$relative)}
        $source=[IO.Path]::GetFullPath((Join-Path $root $relative))
        if(!$source.StartsWith($root+[IO.Path]::DirectorySeparatorChar,[StringComparison]::OrdinalIgnoreCase)){throw 'Release payload escaped its root.'}
        # Reject links/junctions at every component, including the release root.
        $component=$source
        while($component.Length -ge $root.Length){
            $item=Get-Item -LiteralPath $component -Force -ErrorAction Stop
            if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){throw ('Linked release payload is not supported: '+$relative)}
            if($component -eq $root){break}
            $component=[IO.Path]::GetDirectoryName($component)
        }
        if(!(Test-Path -LiteralPath $source -PathType Leaf)){throw ('Missing release payload: '+$relative)}
        $hash=Get-ZoneFpvFileSha256 $source
        if($hash -ne $entry.sha256){throw ('Release payload hash mismatch: '+$relative)}
        if($relative.StartsWith('mod/')){
            $runtime.Add([pscustomobject]@{Relative=$relative.Substring(4);Source=$source;Hash=$hash})
        }else{
            $packages.Add([pscustomobject]@{Name=$relative.Substring(9);Source=$source;Hash=$hash})
        }
    }
    foreach($name in $required){if(!$seen.ContainsKey($name)){throw ('Required release payload not declared: '+$name)}}
    if($packages.Count -ne 4){throw 'Complete thermal/armament container set is required.'}
    return [pscustomobject]@{Release=$manifest.release;Runtime=$runtime.ToArray();Packages=$packages.ToArray()}
}

function Assert-ZoneFpvRuntimeRequirements([string]$RuntimeRoot){
    # Do not silently rewrite another runtime's hooks. Reject a known-disabled
    # EngineTick pump with an actionable error instead of reporting success.
    $path=Join-Path $RuntimeRoot 'UE4SS-settings.ini'
    if(!(Test-Path -LiteralPath $path -PathType Leaf)){return}
    $section='';$values=@()
    foreach($line in [IO.File]::ReadAllLines($path)){
        $text=($line -replace '[;#].*$','').Trim()
        if($text -match '^\[([^\]]+)\]$'){$section=$Matches[1].Trim();continue}
        if($section -eq 'Hooks' -and $text -match '^HookEngineTick\s*=\s*(.*?)\s*$'){$values+= $Matches[1]}
    }
    if($values.Count -gt 1){throw 'Ambiguous [Hooks] HookEngineTick entries. Resolve the duplicates using the instructions for your UE4SS version, then retry. No game files were changed.'}
    if($values.Count -eq 1 -and $values[0] -notmatch '^(1|true)$'){
        throw 'ZoneFPV requires the EngineTick hook, but [Hooks] HookEngineTick is disabled or invalid. Enable it using the instructions for your compatible UE4SS build, then retry. The installer preserved your settings; no game files were changed.'
    }
}
