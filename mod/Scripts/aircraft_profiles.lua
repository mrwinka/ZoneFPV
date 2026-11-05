-- Portable, data-only complete aircraft profiles. The shared schema is also
-- compiled into the native F6 editor; imported text is never evaluated as Lua.
local M={maxBytes=16384,header='ZoneFPVAircraft 1'}
local here=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])')
local rates=dofile(here..'rates.lua')
local schemaFile=assert(io.open(here..'aircraft_profile_fields.inc','r'))
local schemaText=schemaFile:read(32769);schemaFile:close();assert(#schemaText<=32768,'Aircraft schema too large')
M.fields={};local byName={}
for line in schemaText:gmatch('[^\r\n]+')do
    local name,low,high,default,integer,section,label=line:match('^FIELD%("([^"]+)",([^,]+),([^,]+),([^,]+),(%d),(%d),"([^"]+)"%)$')
    if name then
        local f={name=name,min=assert(tonumber(low)),max=assert(tonumber(high)),default=assert(tonumber(default)),integer=integer=='1',section=tonumber(section),label=label}
        M.fields[#M.fields+1]=f;byName[name]=f
    end
end
assert(#M.fields>60,'Aircraft schema missing')
local function finite(v)return type(v)=='number'and v==v and math.abs(v)<math.huge end
local function decimal(s)
    if not s or #s>24 or not(s:match('^%-?%d+$')or s:match('^%-?%d+%.%d+$'))then return end
    local v=tonumber(s);if finite(v)then return v end
end
function M.defaults()
    local p={};for _,f in ipairs(M.fields)do p[f.name]=f.default end;return p
end
function M.rateProfile(p)
    local r=rates.defaults(({'LEGACY','ACTUAL','BETAFLIGHT'})[p['rates.model']+1])
    for _,axis in ipairs({'roll','pitch','yaw'})do for _,field in ipairs({'rcRate','superRate','expo','limit'})do r[axis][field]=p['rates.'..axis..'.'..field]end end
    return r
end
function M.validate(p)
    if type(p)~='table'then return false,'profile_type'end
    for key in pairs(p)do if not byName[key]then return false,'unknown_field'end end
    for _,f in ipairs(M.fields)do
        local v=p[f.name];if not finite(v)or v<f.min or v>f.max or(f.integer and v%1~=0)then return false,f.name end
    end
    if p['battery.capacity']%50~=0 then return false,'battery.capacity'end
    for _,name in ipairs({'link.controlDropEvery','link.videoDropEvery'})do if p[name]>0 and p[name]<2 then return false,name end end
    if not rates.validate(M.rateProfile(p))then return false,'rates_limits'end
    return true
end
function M.serialize(p)
    if not M.validate(p)then return end
    local rows={M.header};for _,f in ipairs(M.fields)do
        local text=string.format('%.17f',p[f.name]):gsub('0+$',''):gsub('%.$','');if text=='-0'then text='0'end
        rows[#rows+1]=f.name..'='..text
    end
    return table.concat(rows,'\n')..'\n'
end
function M.parse(text)
    if type(text)~='string'or #text>M.maxBytes or text:find('%z')then return nil,'size_or_binary'end
    local p={};local first=true
    for row in(text..'\n'):gmatch('(.-)\n')do
        row=row:gsub('\r$','');if first then if row~=M.header then return nil,'version'end;first=false
        elseif row~=''then
            local name,value=row:match('^([%w_.]+)=(.-)$')
            if not byName[name]or p[name]~=nil then return nil,'unknown_or_duplicate'end
            p[name]=decimal(value);if p[name]==nil then return nil,'invalid_number'end
        end
    end
    -- Retired sub-1x values in a complete saved v1 profile migrate in memory.
    -- Do not reject the entire custom assembly or rewrite the user's file.
    if finite(p.speed_preset)and p.speed_preset>=0 and p.speed_preset<1 then p.speed_preset=1 end
    local ok,reason=M.validate(p);if not ok then return nil,reason end;return p
end
function M.load(root)
    local file=io.open(root..'aircraft-profile.txt','rb');if not file then return nil,'missing'end
    local text=file:read(M.maxBytes+1);file:close();return M.parse(text)
end
-- File replacement in production is owned by the native editor (MoveFileEx).
-- Lua only validates the complete snapshot before swapping live option tables.
local function put(tableValue,path,value)
    local target=tableValue;local parts={};for part in path:gmatch('[^.]+')do parts[#parts+1]=part end
    for i=1,#parts-1 do target[parts[i]]=target[parts[i]]or{};target=target[parts[i]]end
    target[parts[#parts]]=value
end
function M.apply(p,cfg,battery)
    local ok,reason=M.validate(p);if not ok then return false,reason end
    local physics,experiments,pack={},{wind={},link={}},{enabled=p['battery.enabled']==1,capacity=p['battery.capacity'],cells=p['battery.cells']}
    for _,f in ipairs(M.fields)do
        local name=f.name
        if name:match('^physics%.')then put(physics,name:sub(9),p[name])
        elseif name:match('^wind%.')or name:match('^link%.')then put(experiments,name,p[name])
        elseif not name:find('.',1,true)and name~='presetId'then cfg[name]=p[name]end
    end
    physics.enabled=p['physics.enabled']==1;physics.profileId=p.presetId
    if p['physics.batteryMassAuto']==1 then physics.batteryMassKg=nil end
    -- A complete build describes its own motor/pack combination. Keep that
    -- nominal rating fixed when a later payload/pack edit changes actual mass.
    local packMass=physics.batteryMassKg or(.025+3.7*pack.cells*(pack.capacity/1000)/155)
    cfg.aircraftPower={massKg=physics.bodyMassKg+packMass+physics.cameraMassKg,cells=pack.cells}
    -- Retired journal fields are accepted in saved v1 profiles but never activated.
    for _,name in ipairs({'wind','link'})do experiments[name].enabled=p[name..'.enabled']==1 end
    cfg.rates=M.rateProfile(p);cfg.aircraftPhysics=physics;cfg.experiments=experiments;cfg.aircraftProfile=p
    cfg.aircraftBattery=pack
    if battery then battery.enabled,battery.capacity,battery.cells=pack.enabled,pack.capacity,pack.cells end
    return true
end
function M.importCLI(text,p)
    p=p or M.defaults();local r,report=rates.importCLI(text,M.rateProfile(p));if not r then return nil,report end
    local nextProfile={};for key,value in pairs(p)do nextProfile[key]=value end
    nextProfile['rates.model']=r.model=='ACTUAL'and 1 or 2;nextProfile.presetId=0
    for _,axis in ipairs({'roll','pitch','yaw'})do for _,field in ipairs({'rcRate','superRate','expo','limit'})do nextProfile['rates.'..axis..'.'..field]=r[axis][field]end end
    if not M.validate(nextProfile)then return nil,'out_of_range'end;return nextProfile,report
end
-- Illustrative assemblies, not measurements/certification of a commercial kit.
function M.preset(id)
    if id~=1 and id~=2 and id~=3 then return M.defaults()end
    local p=M.defaults();p.presetId=id;p['physics.enabled']=1
    -- Ready builds use a measured, moderate Acro stick range. Custom profiles
    -- and imported transmitter rate curves retain their exact selected values.
    p.roll_rate=360;p.pitch_rate=360;p.yaw_rate=300;p.expo=.25;p.rate_response=.06;p.motor_response=.035
    if id==1 then
        p['physics.bodyMassKg']=.22;p['physics.batteryMassKg']=.105;p['physics.batteryMassAuto']=0;p['physics.cameraMassKg']=.025;p['physics.propDiameterM']=.0762
        p['physics.bodySizeM.x']=.14;p['physics.bodySizeM.y']=.14;p['physics.bodySizeM.z']=.04
        p['physics.batterySizeM.x']=.055;p['physics.batterySizeM.y']=.03;p['physics.batterySizeM.z']=.035
        p['physics.armLengthM']=.06;p['physics.cameraPosition.x']=.045;p['battery.capacity']=850;p['battery.cells']=4
        p['physics.torqueNm.roll']=.12;p['physics.torqueNm.pitch']=.12;p['physics.torqueNm.yaw']=.045;p.camera_tilt=20;p.radius=.10;p.thrust_to_weight=3.5
    elseif id==3 then
        p['physics.bodyMassKg']=.48;p['physics.batteryMassKg']=.40;p['physics.batteryMassAuto']=0;p['physics.cameraMassKg']=.04;p['physics.propDiameterM']=.1778
        p['physics.bodySizeM.x']=.28;p['physics.bodySizeM.y']=.28;p['physics.bodySizeM.z']=.05
        p['physics.batterySizeM.x']=.10;p['physics.batterySizeM.y']=.045;p['physics.batterySizeM.z']=.05
        p['physics.armLengthM']=.125;p['physics.cameraPosition.x']=.09;p['battery.capacity']=3000;p['battery.cells']=6
        p['physics.torqueNm.roll']=.5;p['physics.torqueNm.pitch']=.5;p['physics.torqueNm.yaw']=.16;p.camera_tilt=25;p.radius=.16;p.thrust_to_weight=4
    end
    return p
end
-- An explicit editor action, not an automatic replacement of physical options.
-- Keep the ready builds unchanged; grow a small motor layout only when its
-- nominal body footprint is smaller than the edited body. All six values grow
-- together so a repeated fit is an exact no-op rather than compounding gains.
function M.fitMotors(profile)
    local valid,reason=M.validate(profile);if not valid then return nil,reason end
    local nominal=math.max(profile['physics.armLengthM']*(.14/.06),profile['physics.propDiameterM']*(.14/.0762))
    local body=math.max(profile['physics.bodySizeM.x'],profile['physics.bodySizeM.y'])
    local scale=math.max(1,body/nominal)
    local keys={arm='physics.armLengthM',prop='physics.propDiameterM',yaw='physics.yawMomentArmM',
        rollTorque='physics.torqueNm.roll',pitchTorque='physics.torqueNm.pitch',yawTorque='physics.torqueNm.yaw'}
    local nextProfile={};for key,value in pairs(profile)do nextProfile[key]=value end
    local summary={scale=scale,bodySpan=body,nominalSpan=nominal,before={},after={},changed=scale>1+1e-12}
    for label,key in pairs(keys)do
        summary.before[label]=profile[key]
        summary.after[label]=summary.changed and profile[key]*scale or profile[key]
        nextProfile[key]=summary.after[label]
    end
    if summary.changed then nextProfile.presetId=0 end
    local ok,why=M.validate(nextProfile);if not ok then return nil,'fit_out_of_range:'..tostring(why),summary end
    return nextProfile,summary
end
return M
