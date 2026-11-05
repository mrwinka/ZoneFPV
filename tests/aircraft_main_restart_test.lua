local root=assert(arg[1],'isolated existing fixture directory required')
local function read(path)local f=assert(io.open(path,'rb'));local t=f:read('a');f:close();return t end
local function write(path,t)local f=assert(io.open(path,'wb'));assert(f:write(t));assert(f:close())end
local profiles=dofile('mod/Scripts/aircraft_profiles.lua')
local settings=dofile('mod/Scripts/flight_settings.lua')
local packs=dofile('mod/Scripts/battery_settings.lua')
local source=read('mod/Scripts/main.lua')
local batteryBranch=assert(source:match('(    local batteryValue=command:match.-)%s*local impactValue=command:match'))
local start=assert(source:find("    local values=command:match('^FPVSettings (.+)$')",1,true))
local stop=assert(source:find('    local controller=localController:get(os.clock())',start,true))
local flightBranch=source:sub(start,stop-1)
local function fixture(id)
 local custom=profiles.defaults();custom['physics.bodySizeM.x']=.73;custom['physics.bodySizeM.y']=.72
 write(root..'aircraft-profile.txt',assert(profiles.serialize(custom)))
 local cfg,pack={},{};assert(profiles.apply(custom,cfg,pack));assert(settings.loadAircraft(root,cfg,pack))
 assert(settings.selectAircraftPreset(root,cfg,pack,id))
 local exits=0
 local env=setmetatable({cfg=cfg,batterySettings=pack,flightSettings=settings,batteryStorage=packs,root=root,
   session=nil,exit=function()exits=exits+1 end},{__index=_G})
 local command=assert(load('return function(command)\n'..batteryBranch..'\n'..flightBranch..'\nreturn false end','@actual-main-basic-profile-commands','t',env))()
 return cfg,pack,command,env,function()return exits end
end
for id=1,3 do
 local cfg,pack,command=fixture(id);local expected=profiles.preset(id)
 assert(command('FPVSettings 2.75 33'),'main must persist complete edited ready aircraft')
 assert(cfg.aircraftPreset==0 and cfg.aircraftProfile['physics.bodySizeM.x']==expected['physics.bodySizeM.x'])
 local reboot,rebootPack={},{};assert(settings.loadAircraft(root,reboot,rebootPack))
 assert(reboot.speed_preset==2.75 and reboot.camera_tilt==33 and reboot.aircraftPhysics.bodySizeM.x==cfg.aircraftPhysics.bodySizeM.x)
 assert(settings.selectAircraftPreset(root,cfg,pack,id))
 assert(command('FPVBattery 1 2000 6'))
 reboot,rebootPack={},{};assert(settings.loadAircraft(root,reboot,rebootPack))
 assert(rebootPack.capacity==2000 and rebootPack.cells==6 and reboot.aircraftPhysics.bodySizeM.x==expected['physics.bodySizeM.x'])
end
print('PASS actual main flight/battery commands retain all three ready geometries after full Lua restart')
for _,kind in ipairs({'flight','battery'})do
 local cfg,pack,command,env,exits=fixture(1)
 local oldSpeed,oldTilt=cfg.speed_preset,cfg.camera_tilt
 local oldEnabled,oldCapacity,oldCells=pack.enabled,pack.capacity,pack.cells
 env.session={}
 local foreign=profiles.preset(3);write(root..'aircraft-profile.txt',assert(profiles.serialize(foreign)))
 local foreignBytes=read(root..'aircraft-profile.txt')
 local ok,why=command(kind=='flight'and'FPVSettings 2.75 33'or'FPVBattery 1 2000 6')
 assert(not ok and why=='profile_changed','main must surface newer complete-profile conflict')
 assert(cfg.speed_preset==oldSpeed and cfg.camera_tilt==oldTilt and pack.enabled==oldEnabled and pack.capacity==oldCapacity and pack.cells==oldCells,
  'rejected command must preserve effective runtime aircraft basics')
 assert(exits()==0 and read(root..'aircraft-profile.txt')==foreignBytes,'rejection cannot exit or overwrite the newer complete profile')
end
print('PASS actual main rejects profile conflict and rolls back basic memory without rewriting foreign preferences')
