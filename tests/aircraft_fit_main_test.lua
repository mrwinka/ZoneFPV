local root=assert(arg[1],'isolated own test directory required')
local function read(p)local f=assert(io.open(p,'rb'));local t=f:read('a');f:close();return t end
local function write(p,t)local f=assert(io.open(p,'wb'));assert(f:write(t));assert(f:close())end
local profiles=dofile('mod/Scripts/aircraft_profiles.lua')
local settings=dofile('mod/Scripts/flight_settings.lua')
local model=dofile('mod/Scripts/pda_model.lua')
local source=read('mod/Scripts/main.lua')
local first=assert(source:find("    if command=='FPVAircraftFitMotors'then",1,true))
local last=assert(source:find("    if command=='FPVAircraftPresetCurrent'then",first,true))
local branch=source:sub(first,last-1)
local function seed()
 local p=profiles.preset(1);p.presetId=0;p['physics.bodySizeM.x']=.77;p['physics.bodySizeM.y']=.84
 write(root..'aircraft-profile.txt',assert(profiles.serialize(p)))
 os.remove(root..'aircraft-preset.txt')
 local cfg,pack={},{};assert(settings.loadAircraft(root,cfg,pack));assert(settings.selectAircraftPreset(root,cfg,pack,0))
 return cfg,pack
end
local function fitRow(cfg,pending)
 local pages=model.sections({cfg=cfg,settings={pending=pending}})
 for _,r in ipairs(pages[13].rows)do if r.key=='Подобрать моторы под габариты'then return r end end
 error('explicit fit action missing from aircraft build page')
end
local cfg,pack=seed();local old=cfg.aircraftProfile
local preview=fitRow(cfg,false);assert(not preview.disabled and preview.command()=='FPVAircraftFitMotors')
assert(preview.help:find('0.720',1,true)and preview.help:find('18.0',1,true),'preview must show the proposed span and prop size')
assert(fitRow(cfg,true).disabled and fitRow(cfg,true).command()==nil,'pending field saves must block fit action')
local exits,validations=0,0
local settingsPending=false
local env=setmetatable({root=root,cfg=cfg,batterySettings=pack,flightSettings=settings,session={},
 pdaSettings={snapshot=function()return{pending=settingsPending}end},
 flight={validate=function(c)assert(c==cfg);validations=validations+1 end}},{__index=_G})
env.exit=function()
 exits=exits+1
 assert(cfg.aircraftProfile==old,'old live aircraft must remain unchanged until exit')
 local saved=assert(profiles.parse(read(root..'aircraft-profile.txt')))
 assert(saved['physics.armLengthM']>.3,'complete fit must be committed before retiring flight')
 env.session=nil
end
local execute=assert(load('return function(command)\n'..branch..'\nreturn false end','@actual-main-fit-command','t',env))()
local savedBefore=read(root..'aircraft-profile.txt');local choiceBefore=read(root..'aircraft-preset.txt')
settingsPending=true
local denied,denial=execute(preview.command())
assert(not denied and denial=='settings_pending'and exits==0 and validations==0 and cfg.aircraftProfile==old
 and read(root..'aircraft-profile.txt')==savedBefore and read(root..'aircraft-preset.txt')==choiceBefore,
 'fresh pending authority must deny a previously enabled fit without disk commit, exit, or live apply')
settingsPending=false
print('PASS fresh queued field-save authority rejects stale motor-fit command without mutation')
assert(execute(preview.command())and exits==1 and validations==1)
assert(cfg.aircraftProfile['physics.bodySizeM.x']==.77 and pack.capacity==850)
assert(fitRow(cfg,false).disabled,'successful fit must be idempotent in PDA')
local reboot,rebootPack={},{};assert(settings.loadAircraft(root,reboot,rebootPack))
assert(reboot.aircraftPhysics.armLengthM==cfg.aircraftPhysics.armLengthM and rebootPack.capacity==pack.capacity)
assert(execute('FPVAircraftFitMotors')and exits==1,'repeating an unchanged fit must not retire flight again')
print('PASS actual PDA preview -> main fit commit -> old flight retirement -> apply -> restart/idempotence')
cfg,pack=seed();env.cfg=cfg;env.batterySettings=pack;env.session={}
local before=cfg.aircraftProfile
local foreign=profiles.preset(3);write(root..'aircraft-profile.txt',assert(profiles.serialize(foreign)))
local foreignBytes=read(root..'aircraft-profile.txt');local priorExits=exits
-- A fit previews the latest committed profile. An unchanged ready build is
-- applied only after the old flight retires, never guessed from stale UI.
env.exit=function()exits=exits+1;assert(cfg.aircraftProfile==before);env.session=nil end
assert(execute('FPVAircraftFitMotors')and cfg.aircraftPhysics.bodySizeM.x==foreign['physics.bodySizeM.x'])
assert(read(root..'aircraft-profile.txt')==foreignBytes and exits==priorExits+1)
print('PASS fit command applies latest committed complete profile without overwriting a newer ready-sized file')
cfg,pack=seed();env.cfg=cfg;env.batterySettings=pack;env.session={}
local held=cfg.aircraftProfile
env.exit=function()exits=exits+1 end -- native cleanup still owns old flight
local ok,why=execute('FPVAircraftFitMotors')
assert(not ok and why=='fpv_cleanup_pending'and cfg.aircraftProfile==held)
env.session=nil;assert(execute('FPVAircraftFitMotors')and cfg.aircraftProfile~=held)
print('PASS pending native cleanup cannot apply a new aircraft through the old flight')
