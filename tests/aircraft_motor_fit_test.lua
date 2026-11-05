local base='build/rc3-field-debug-2221/'
local root=assert(arg[1])..'/'
local function read(path)local f=io.open(path,'rb');if not f then return end;local t=f:read('a');f:close();return t end
local function write(path,t)local f=assert(io.open(path,'wb'));assert(f:write(t));assert(f:close())end
local path=arg[2]or'mod/Scripts/aircraft_profiles.lua'
local profiles=assert(load(assert(read(path)),'@mod/Scripts/aircraft_profiles.lua'))()
local settingsPath=arg[3]or'mod/Scripts/flight_settings.lua'
local settings=assert(load(assert(read(settingsPath)),'@mod/Scripts/flight_settings.lua'))()
local flight=dofile('mod/Scripts/flight.lua')
local batteries=dofile('mod/Scripts/battery.lua')
local physics=dofile('mod/Scripts/aircraft_physics.lua')
local original=assert(read(base..'diagnostic/runtime/aircraft-profile.txt'));local field=assert(profiles.parse(original))
local changed={['presetId']=true,['physics.armLengthM']=true,['physics.propDiameterM']=true,['physics.yawMomentArmM']=true,
 ['physics.torqueNm.roll']=true,['physics.torqueNm.pitch']=true,['physics.torqueNm.yaw']=true}
local function eq(a,b)for _,f in ipairs(profiles.fields)do assert(a[f.name]==b[f.name],f.name)end end
local function make(p)local c,b=dofile('mod/Scripts/config.lua'),{};assert(profiles.apply(p,c,b));c.flight_mode='acro';return c,b end
local function fly(p,axis)
 local c,b=make(p);local s=flight.new({x=0,y=0,z=100},0);s.battery=batteries.new(b)
 local u={roll=0,pitch=0,yaw=0,throttle=(-.75+math.sqrt(.75^2+1/c.thrust_to_weight))/.5};u[axis]=1
 local target=math.abs(flight.rate(1,c[axis..'_rate'],c.expo,c.deadband));local key=({roll='x',pitch='y',yaw='z'})[axis];local t90
 for i=1,240 do
  flight.step(s,u,c,1/240);local p=s.aircraftPhysics
  assert(not p.manualRecovery and not p.groundReversible)
  for k=1,4 do assert(p.rotorForces[k]>=-1e-9 and p.rotorForces[k]<=p.maximumRotorForceN+1e-8)end
  assert(s.battery.requestedPowerW<=s.battery.voltage*s.battery.currentA+1e-6,'fit must stay within this pack delivered power')
  if not t90 and math.abs(s.omega[key])>=.9*target then t90=i/240 end
 end
 return math.abs(s.omega[key])/target,t90
end
local groups=0;local function test(name,fn)fn();groups=groups+1;print('PASS '..name)end
test('explicit matched motor proposal makes actual saved77x84cm plant responsive without changing body/mass/rates/battery',function()
 -- The before control models the old editor action as no configuration change,
 -- then measures actual rate trajectory, rather than asserting a helper exists.
 local fitted,summary=field,nil;if profiles.fitMotors then fitted,summary=profiles.fitMotors(field)end
 local fraction,t90=fly(fitted,'yaw');assert(fraction>=.9 and t90<=.8,'explicit motor fit must deliver90percent yaw rate within.8s on the saved field build')
 assert(summary and summary.changed)
 for _,f in ipairs(profiles.fields)do if not changed[f.name]then assert(fitted[f.name]==field[f.name],f.name)end end
 for _,axis in ipairs({'roll','pitch'})do local _,t=fly(fitted,axis);assert(t and t<=.3,axis)end
 print(string.format('METRIC saved-field yaw_t90=%.5f arm=%.5f prop=%.5f torque=%.5f/%.5f/%.5f',t90,fitted['physics.armLengthM'],fitted['physics.propDiameterM'],fitted['physics.torqueNm.roll'],fitted['physics.torqueNm.pitch'],fitted['physics.torqueNm.yaw']))
end)
test('fit floor is idempotent; all3 ready profiles unchanged; out of range proposal rejected without clamping',function()
 for id=1,3 do local p=profiles.preset(id);local fit,s=assert(profiles.fitMotors(p));eq(p,fit);assert(not s.changed)end
 local fit=assert(profiles.fitMotors(field));local twice,s=profiles.fitMotors(fit);eq(fit,twice);assert(not s.changed)
 local large={};for k,v in pairs(field)do large[k]=v end;large['physics.bodySizeM.x']=2
 local before=profiles.serialize(large);local fit,reason=profiles.fitMotors(large);assert(not fit and reason:find('fit_out_of_range:',1,true)==1 and profiles.serialize(large)==before)
end)
local function prepare(id)
 write(root..'aircraft-profile.txt',original);os.remove(root..'aircraft-preset.txt')
 local c,b=dofile('mod/Scripts/config.lua'),{};assert(settings.loadAircraft(root,c,b));assert(settings.selectAircraftPreset(root,c,b,id or 0));return c,b
end
test('safe full snapshot commits before live apply; restart and repeated explicit operation preserve fit and all other fields',function()
 local c,b=prepare();local prior=c.aircraftProfile;local choice,reason,s=settings.fitAircraftMotors(root,c,b)
 assert(choice and not reason and s.changed and c.aircraftProfile==prior and not choice.unchanged)
 local committed=assert(profiles.parse(read(root..'aircraft-profile.txt')));eq(choice.custom,committed)
 assert(settings.applySavedAircraftChoice(choice,c,b));local fresh,pack=dofile('mod/Scripts/config.lua'),{};assert(settings.loadAircraft(root,fresh,pack));eq(c.aircraftProfile,fresh.aircraftProfile)
 local raw,selected=read(root..'aircraft-profile.txt'),read(root..'aircraft-preset.txt')
 local unchanged,_,summary=settings.fitAircraftMotors(root,c,b);assert(unchanged and unchanged.unchanged and not summary.changed)
 assert(read(root..'aircraft-profile.txt')==raw and read(root..'aircraft-preset.txt')==selected)
end)
test('named choice fits its actual ready plant and never secretly edits the preserved large custom',function()
 local c,b=prepare(1);local selected=read(root..'aircraft-preset.txt');local choice,_,s=settings.fitAircraftMotors(root,c,b)
 assert(choice and choice.unchanged and not s.changed and c.aircraftPreset==1)
 assert(read(root..'aircraft-profile.txt')==original and read(root..'aircraft-preset.txt')==selected)
end)
test('failed commit and selection change at actual rename boundary leave live cfg untouched and preserve newer choice',function()
 local c,b=prepare();local prior=c.aircraftProfile;local rename=os.rename
 os.rename=function(a,z)if a==root..'aircraft-basics.tmp'then return nil,'injected'end;return rename(a,z)end
 local choice=settings.fitAircraftMotors(root,c,b);os.rename=rename
 assert(not choice and c.aircraftProfile==prior and read(root..'aircraft-profile.txt')==original)
 c,b=prepare();prior=c.aircraftProfile
 os.rename=function(a,z)
  if a==root..'aircraft-profile.txt'then write(root..'aircraft-preset.txt','3 '..c.aircraftCustomStamp..'\n')end
  return rename(a,z)
 end
 local reason;choice,reason=settings.fitAircraftMotors(root,c,b);os.rename=rename
 assert(not choice and reason=='selection_changed'and c.aircraftProfile==prior and read(root..'aircraft-profile.txt')==original)
 assert(read(root..'aircraft-preset.txt'):match('^3 ')and not read(root..'aircraft-basics.rollback'))
 c,b=prepare();prior=c.aircraftProfile;local newerChoice
 os.rename=function(a,z)
  local ok,why,code=rename(a,z)
  if ok and a==root..'aircraft-basics.tmp'then
   local other,otherPack=make(field);assert(settings.selectAircraftPreset(root,other,otherPack,3));newerChoice=read(root..'aircraft-preset.txt')
  end
  return ok,why,code
 end
 choice,reason=settings.fitAircraftMotors(root,c,b);os.rename=rename
 assert(not choice and reason=='selection_changed'and c.aircraftProfile==prior,'post-publication newer selector must reject immediate apply before flight exit')
 assert(read(root..'aircraft-preset.txt')==newerChoice and settings.savedAircraftChoice(root,c,b).id==3,'preserve the newer selector and the source bytes it stamped')
 assert(not read(root..'aircraft-basics.tmp')and not read(root..'aircraft-basics.rollback'),'successful source publication must not strand an owned recovery file')
end)
print('PASS groups='..groups..'; own disk and physical-model fixtures only; no user prefs or game changes')
