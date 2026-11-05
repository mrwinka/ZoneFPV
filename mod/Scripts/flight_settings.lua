local M={}
local multipliers=dofile(debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])')..'impact_settings.lua')
function M.parse(text)
    if not text or #text>64 then return end
    local speed,tilt=text:match('^([%d%.]+) (%d+)%s*$')
    speed,tilt=multipliers.parse(speed),tonumber(tilt)
    if speed~=nil and tilt and tilt<=60 then return math.max(1,speed),tilt end
end
function M.apply(cfg,speed,tilt)
    assert(type(speed)=='number' and speed==speed and speed>=1 and speed<=5 and type(tilt)=='number' and tilt%1==0 and tilt>=0 and tilt<=60,'Invalid FPV settings')
    cfg.speed_preset=speed;cfg.camera_tilt=tilt
end
function M.load(root,cfg)
    local file=io.open(root..'flight-settings.txt','r');if not file then return end
    local speed,tilt=M.parse(file:read(65));file:close()
    if speed then M.apply(cfg,speed,tilt) end
end
function M.save(root,cfg,speed,tilt)
    if type(speed)~='number' or speed~=speed or speed<1 or speed>5 or type(tilt)~='number' or tilt%1~=0 or tilt<0 or tilt>60 then return false end
    local dest=io.open(root..'flight-settings.txt','w');if not dest then return false end
    local ok=dest:write(string.format('%.6f %d\n',speed,tilt));local closed=dest:close()
    if not ok or not closed then return false end
    M.apply(cfg,speed,tilt);return true
end
local aircraft
local function aircraftModule()
    if not aircraft then aircraft=dofile(debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])')..'aircraft_profiles.lua')end
    return aircraft
end
local function readAircraft(root)
    local file,_,code=io.open(root..'aircraft-profile.txt','rb');if not file then return false,code and code~=2 and'io_error'or'missing'end
    local text=file:read(16385);file:close()
    if type(text)~='string'or #text>16384 or not text:match('^ZoneFPVAircraft 1[\r\n]')then return false,'invalid_profile',text end
    local profile,reason=aircraftModule().parse(text);return profile,reason,text
end
-- This preference stamp detects an independently saved custom profile; it is
-- not an authority token. Every selected profile still passes full validation.
local function stamp(text)
    if text==nil then return '-'end
    local a,b=1,0;for i=1,#text do a=(a+text:byte(i))%65521;b=(b+a)%65521 end
    return string.format('%08x',b*65536+a)
end
local function saveChoice(root,id,sourceStamp)
    local file=io.open(root..'aircraft-preset.txt','wb');if not file then return false end
    local ok=file:write(tostring(id)..' '..sourceStamp..'\n');local closed=file:close();return not not(ok and closed)
end
local function customProfile(cfg,battery)
    local p=cfg.aircraftCustomProfile or cfg.aircraftProfile
    if p then return p end
    local module=aircraftModule();p=module.defaults()
    for _,field in ipairs(module.fields)do
        local parts={};for part in field.name:gmatch('[^.]+')do parts[#parts+1]=part end
        local source=cfg;local first=1
        if parts[1]=='physics'then source=cfg.aircraftPhysics;first=2
        elseif parts[1]=='wind'or parts[1]=='link'or parts[1]=='journal'then source=cfg.experiments end
        for i=first,#parts do source=type(source)=='table'and source[parts[i]]or nil end
        if type(source)=='boolean'then source=source and 1 or 0 end
        if field.name=='rates.model'then source=({LEGACY=0,ACTUAL=1,BETAFLIGHT=2})[source]end
        if source~=nil then p[field.name]=source end
    end
    p.presetId=0
    if cfg.aircraftPhysics then p['physics.batteryMassAuto']=cfg.aircraftPhysics.batteryMassKg==nil and 1 or 0 end
    if battery then p['battery.enabled']=battery.enabled and 1 or 0;p['battery.capacity']=battery.capacity;p['battery.cells']=battery.cells end
    return p
end
function M.selectAircraftPreset(root,cfg,battery,id)
    if type(id)~='number'or id%1~=0 or id<0 or id>3 then return false,'invalid_preset'end
    -- A native basic/field edit can atomically replace the preserved custom
    -- while this Lua instance is alive. Stamp the actual validated bytes, never
    -- a cached stamp from entry/startup.
    local custom,reason,text=readAircraft(root)
    if not custom and reason~='missing'then return false,reason end
    local module=aircraftModule();custom=custom or customProfile(cfg,battery)
    local profile=id==0 and custom or module.preset(id)
    if not module.validate(profile)then return false,'invalid_profile'end
    -- The named-build selector never overwrites an imported/custom profile.
    if not saveChoice(root,id,stamp(text))then return false,'write_failed'end
    cfg.aircraftCustomStamp=stamp(text);cfg.aircraftCustomProfile=custom;module.apply(profile,cfg,battery);cfg.aircraftPreset=id
    return true
end
-- Native helper notifications carry no old selection. Resolve the latest
-- atomically persisted choice, validated against the actual custom file. This
-- also keeps a queued notification from overwriting a newer closed-game choice.
function M.savedAircraftChoice(root,cfg,battery)
    local custom,reason,text=readAircraft(root)
    if not custom and reason~='missing'then return false,reason end
    local file=io.open(root..'aircraft-preset.txt','rb');local choice=file and file:read(33);if file then file:close()end
    local id,sourceStamp
    if type(choice)=='string'and #choice<=32 then id,sourceStamp=choice:match('^([0-3]) ([%da-f%-]+)%s*$')end
    id=tonumber(id)
    if not id or sourceStamp~=stamp(text)then return false,'stale_preset'end
    if id==0 and not custom then return false,'missing_profile'end
    custom=custom or customProfile(cfg,battery)
    if not aircraftModule().validate(custom)then return false,'invalid_profile'end
    return{id=id,custom=custom,sourceStamp=sourceStamp}
end
function M.applySavedAircraftChoice(choice,cfg,battery)
    if type(choice)~='table'or type(choice.id)~='number'or choice.id%1~=0 or choice.id<0 or choice.id>3
        or not aircraftModule().validate(choice.custom)then return false,'invalid_preset'end
    local profile=choice.id==0 and choice.custom or aircraftModule().preset(choice.id)
    if not aircraftModule().apply(profile,cfg,battery)then return false,'invalid_profile'end
    cfg.aircraftCustomProfile=choice.custom;cfg.aircraftCustomStamp=choice.sourceStamp;cfg.aircraftPreset=choice.id
    -- No write-back: a newer persisted choice may already be queued.
    return true
end
function M.loadAircraft(root,cfg,battery)
    local module=aircraftModule();local profile,reason,text=readAircraft(root)
    cfg.aircraftCustomStamp=stamp(text)
    if profile then module.apply(profile,cfg,battery);cfg.aircraftCustomProfile=profile end
    local file=io.open(root..'aircraft-preset.txt','rb');local choice=file and file:read(32);if file then file:close()end
    local id,sourceStamp;if type(choice)=='string'then id,sourceStamp=choice:match('^([0-3]) ([%da-f%-]+)%s*$')end
    id=tonumber(id)or 0
    if id>0 and sourceStamp==cfg.aircraftCustomStamp and(profile or reason=='missing')then
        cfg.aircraftCustomProfile=customProfile(cfg,battery);module.apply(module.preset(id),cfg,battery);cfg.aircraftPreset=id;return true
    end
    cfg.aircraftPreset=0;return not not profile,reason
end
function M.reloadAircraft(root,cfg,battery)
    local profile,reason,text=readAircraft(root);if not profile then return false,reason end
    if not saveChoice(root,0,stamp(text))then return false,'write_failed'end
    cfg.aircraftCustomStamp=stamp(text)
    aircraftModule().apply(profile,cfg,battery);cfg.aircraftCustomProfile=profile;cfg.aircraftPreset=0;return true
end
local function sameProfile(a,b)
    if not a or not b then return false end
    for _,field in ipairs(aircraftModule().fields)do if a[field.name]~=b[field.name]then return false end end
    return true
end
local function readText(path,limit)
    local file,_,code=io.open(path,'rb');if not file then return nil,code and code~=2 and'io_error'or'missing'end
    local text=file:read(limit+1);local closed=file:close()
    if closed and type(text)=='string'and #text<=limit then return text end
    return nil,'io_error'
end
local function commitAircraft(root,before,text,contextCurrent)
    -- Lua-originated basic commands need the same complete snapshot as native
    -- edits. Stage/read back, compare the source again, and preserve a rollback
    -- file across the Windows rename (which cannot replace an existing file).
    local path,temp,backup=root..'aircraft-profile.txt',root..'aircraft-basics.tmp',root..'aircraft-basics.rollback'
    local _,tempKind=readText(temp,16384);local _,backupKind=readText(backup,16384)
    if tempKind~='missing'or backupKind~='missing'then return false,'write_busy'end
    if contextCurrent and not contextCurrent()then return false,'selection_changed'end
    local file=io.open(temp,'wb');if not file then return false,'write_failed'end
    local wrote=file:write(text);local closed=file:close()
    if not wrote or not closed or readText(temp,16384)~=text then os.remove(temp);return false,'write_failed'end
    if readText(path,16384)~=before then os.remove(temp);return false,'profile_changed'end
    if contextCurrent and not contextCurrent()then os.remove(temp);return false,'selection_changed'end
    if before~=nil and not os.rename(path,backup)then os.remove(temp);return false,'backup_failed'end
    -- A native writer may replace the source between the comparison and move.
    -- Validate what was actually moved before committing over that pathname.
    if before~=nil and readText(backup,16384)~=before then
        os.rename(backup,path);os.remove(temp);return false,'profile_changed'
    end
    if contextCurrent and not contextCurrent()then
        if before~=nil then os.rename(backup,path)end
        os.remove(temp);return false,'selection_changed'
    end
    if not os.rename(temp,path)then
        if before~=nil then os.rename(backup,path)end
        os.remove(temp);return false,'write_failed'
    end
    if readText(path,16384)~=text then return false,'verify_failed'end
    if before~=nil then os.remove(backup)end
    -- A newer selector may already stamp these successfully published bytes.
    -- Preserve both instead of rolling the source back underneath that choice;
    -- reject this command's stale immediate apply before main exits the flight.
    if contextCurrent and not contextCurrent()then return false,'selection_changed'end
    return true
end
function M.syncAircraftBasics(cfg,battery,root)
    if not cfg.aircraftProfile then return root~=nil end
    local nextProfile={};for key,value in pairs(cfg.aircraftProfile)do nextProfile[key]=value end
    nextProfile.speed_preset,nextProfile.camera_tilt=cfg.speed_preset,cfg.camera_tilt
    if battery then nextProfile['battery.enabled']=battery.enabled and 1 or 0;nextProfile['battery.capacity']=battery.capacity;nextProfile['battery.cells']=battery.cells end
    if not aircraftModule().validate(nextProfile)then return false end
    if root then
        nextProfile.presetId=0
        local current,reason,text=readAircraft(root)
        if not current and reason~='missing'then return false,reason end
        -- The native producer normally already committed these exact values.
        -- Adopt them without another write. A different newer file is foreign
        -- to this basic command and must not be replaced from cached options.
        if not sameProfile(current,nextProfile)then
            if stamp(text)~=(cfg.aircraftCustomStamp or '-')then return false,'profile_changed'end
            local serialized=aircraftModule().serialize(nextProfile)
            local ok,why=commitAircraft(root,text,serialized);if not ok then return false,why end
            text=serialized
        end
        aircraftModule().apply(nextProfile,cfg,battery)
        cfg.aircraftCustomStamp=stamp(text);cfg.aircraftCustomProfile=nextProfile;cfg.aircraftPreset=0
        return true
    end
    cfg.aircraftProfile=nextProfile
    if not cfg.aircraftPreset or cfg.aircraftPreset==0 then cfg.aircraftCustomProfile=nextProfile end
    if battery then cfg.aircraftBattery={enabled=battery.enabled,capacity=battery.capacity,cells=battery.cells}end
    return true
end
-- Commit first; the main command retires the old flight only after success,
-- then applies this same choice through applySavedAircraftChoice. No body,
-- battery, rates or complete live option tables are changed by this operation.
function M.fitAircraftMotors(root,cfg,battery)
    local custom,reason,text=readAircraft(root)
    if not custom and reason~='missing'then return false,reason end
    local choiceText,kind=readText(root..'aircraft-preset.txt',32)
    if not choiceText and kind~='missing'then return false,'preset_read_failed'end
    local id,sourceStamp
    if choiceText then id,sourceStamp=choiceText:match('^([0-3]) ([%da-f%-]+)%s*$')end
    id=tonumber(id)
    if not id or sourceStamp~=stamp(text)then id=0 end
    local effective=id>0 and aircraftModule().preset(id)or custom
    if not effective then return false,'missing_profile'end
    local fitted,summary,detail=aircraftModule().fitMotors(effective)
    if not fitted then return false,summary,detail end
    if not summary.changed then
        return{id=id,custom=custom or effective,sourceStamp=stamp(text),
            unchanged=sameProfile(effective,cfg.aircraftProfile)and cfg.aircraftPreset==id},nil,summary
    end
    local function current()
        local value,readKind=readText(root..'aircraft-preset.txt',32)
        return value==choiceText and(value~=nil or readKind=='missing')
    end
    local serialized=aircraftModule().serialize(fitted)
    local ok,why=commitAircraft(root,text,serialized,current);if not ok then return false,why,summary end
    return{id=0,custom=fitted,sourceStamp=stamp(serialized),unchanged=false},nil,summary
end
return M
