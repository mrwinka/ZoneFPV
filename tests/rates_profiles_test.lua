local rates=dofile('mod/Scripts/rates.lua')
local profiles=dofile('mod/Scripts/aircraft_profiles.lua')
local function near(a,b)assert(math.abs(a-b)<1e-8,string.format('%.12f != %.12f',a,b))end
-- Independently evaluated fixtures for the official Betaflight 4.5.2 equations.
local actual=rates.defaults('ACTUAL')
for _,v in ipairs({{0,0},{.25,55},{.5,185},{.75,390},{1,670}})do near(rates.degrees(actual,'roll',v[1]),v[2]);near(rates.degrees(actual,'roll',-v[1]),-v[2])end
actual.roll.expo=50;near(rates.degrees(actual,'roll',.5),114.6875)
local bf=rates.defaults('BETAFLIGHT')
for _,v in ipairs({{.25,60.6060606060606},{.5,153.846153846154},{.75,315.789473684211},{1,666.666666666667}})do near(rates.degrees(bf,'roll',v[1]),v[2])end
bf.roll.expo=30;near(rates.degrees(bf,'roll',.5),113.461538461538)
bf.roll={rcRate=255,superRate=0,expo=0,limit=1998};near(rates.degrees(bf,'roll',.25),527.35)
bf.roll.limit=200;near(rates.degrees(bf,'roll',1),200);near(rates.degrees(bf,'roll',-1),-200)
near(rates.angularVelocity(actual,'roll',.025,650,.35,.025),0)
for _,x in ipairs({-1,-.5,0,.5,1})do near(rates.degrees(nil,'yaw',x,500,.35),500*(.65*x+.35*x^3))end
local good='\n# my single rate profile\nrateprofile 0\nset rates_type = ACTUAL\nset roll_rc_rate = 10\nset roll_srate = 75\nset roll_expo = 25\nset pitch_rate_limit = 900\nset motor_pwm_protocol = DSHOT600\nsave\n'
local imported,report=rates.importCLI(good,actual);assert(imported and report.assigned==5 and report.ignored==2);assert(imported.roll.rcRate==10 and imported.pitch.limit==900)
for _,text in ipairs({'set rates_type = QUICK','set rates_type = ACTUAL\nset roll_rc_rate = -1','set rates_type = ACTUAL\nset roll_srate = 201','set rates_type = BETAFLIGHT\nset roll_srate = 101','set roll_rc_rate = 10','rateprofile 0\nset rates_type = ACTUAL\nrateprofile 1','set rates_type = ACTUAL\nset roll_expo = 10\nset roll_expo = 20','set rates_type = ACTUAL\nset yaw_expo = 1; os.execute(1)',string.rep('x',32769)})do assert(not rates.importCLI(text),text)end
for id=0,3 do
    local p=profiles.preset(id);assert(profiles.validate(p));assert(p['physics.enabled']==(id>0 and 1 or 0) and p['wind.enabled']==0 and p['link.enabled']==0 and p['journal.enabled']==0 and p['rates.model']==0)
    local text=assert(profiles.serialize(p));local round=assert(profiles.parse(text));for k,v in pairs(p)do near(round[k],v)end
    local cfg,battery={},{};assert(profiles.apply(round,cfg,battery));assert(cfg.rates.model=='LEGACY'and cfg.aircraftPhysics.enabled==(id>0) and not cfg.experiments.wind.enabled and cfg.camera_tilt==p.camera_tilt and battery.capacity==p['battery.capacity'])
    assert(cfg.aircraftPhysics.bodyMassKg==p['physics.bodyMassKg']and cfg.aircraftPhysics.cameraPosition.x==p['physics.cameraPosition.x'])
    assert((cfg.aircraftPhysics.batteryMassKg==nil)==(p['physics.batteryMassAuto']==1))
    local physical=dofile('mod/Scripts/aircraft_physics.lua').properties(cfg.aircraftPhysics,battery)
    assert(physical.massKg>.3 and physical.massKg<1 and physical.inertia.x>0 and physical.inertia.y>0 and physical.inertia.z>0)
end
local p=profiles.defaults();local snapshot=profiles.serialize(p)
for _,bad in ipairs({snapshot:gsub('ZoneFPVAircraft 1','ZoneFPVAircraft 2'),snapshot..'unknown=1\n',snapshot..'expo=0\n',snapshot:gsub('physics.bodyMassKg=[^\n]+','physics.bodyMassKg=nan'),snapshot:gsub('battery.capacity=1500','battery.capacity=1525'),snapshot:gsub('link.controlDropEvery=0','link.controlDropEvery=1'),snapshot:gsub('camera_tilt=25\n','')})do assert(not profiles.parse(bad))end
local nextProfile=assert(profiles.importCLI(good,p));assert(nextProfile['rates.model']==1 and nextProfile['rates.roll.rcRate']==10 and nextProfile['physics.bodyMassKg']==p['physics.bodyMassKg'])
local cfg={camera_tilt=17};p['physics.bodyMassKg']=math.huge;assert(not profiles.apply(p,cfg));assert(cfg.camera_tilt==17 and cfg.rates==nil)
local settings=dofile('mod/Scripts/flight_settings.lua');local goodProfile=profiles.defaults();goodProfile['physics.bodyMassKg']=.12345678912345678
local precise=assert(profiles.parse(profiles.serialize(goodProfile)));assert(precise['physics.bodyMassKg']==goodProfile['physics.bodyMassKg'])
local cfg2,battery2={},{};assert(profiles.apply(goodProfile,cfg2,battery2));cfg2.speed_preset=1;cfg2.camera_tilt=33;battery2.capacity=2000;assert(settings.syncAircraftBasics(cfg2,battery2));assert(cfg2.aircraftProfile.speed_preset==1 and cfg2.aircraftProfile['battery.capacity']==2000 and cfg2.aircraftProfile['physics.bodyMassKg']==goodProfile['physics.bodyMassKg'])
local rawOpen=io.open;local customText=assert(profiles.serialize(goodProfile))
local files={['mock/aircraft-profile.txt']=customText};local denied=false
io.open=function(path,mode)
    if mode=='rb'then if not files[path]then return nil end;return{read=function(_,limit)return files[path]:sub(1,limit)end,close=function()return true end}end
    if denied then return nil end
    return{write=function(_,text)files[path]=text;return true end,close=function()return true end}
end
local chosen,pack={},{};assert(settings.loadAircraft('mock/',chosen,pack))
local customMass=chosen.aircraftPhysics.bodyMassKg
assert(not chosen.aircraftPhysics.enabled and chosen.aircraftPreset==0)
assert(settings.selectAircraftPreset('mock/',chosen,pack,1))
assert(chosen.aircraftPhysics.enabled and chosen.aircraftPreset==1 and pack.cells==4 and pack.capacity==850)
assert(files['mock/aircraft-profile.txt']==customText and files['mock/aircraft-preset.txt']:match('^1 %x%x%x%x%x%x%x%x\n$'))
local restarted,bpack={},{};assert(settings.loadAircraft('mock/',restarted,bpack))
assert(restarted.aircraftPreset==1 and restarted.aircraftPhysics.enabled and bpack.cells==4)
assert(settings.selectAircraftPreset('mock/',restarted,bpack,0))
assert(restarted.aircraftPhysics.bodyMassKg==customMass and not restarted.aircraftPhysics.enabled)
assert(files['mock/aircraft-profile.txt']==customText,'preset selection must never replace an imported profile')
denied=true;local previous=restarted.aircraftPhysics
assert(not settings.selectAircraftPreset('mock/',restarted,bpack,3)and restarted.aircraftPhysics==previous)
assert(not settings.selectAircraftPreset('mock/',restarted,bpack,4));denied=false
assert(settings.selectAircraftPreset('mock/',chosen,pack,3));assert(settings.reloadAircraft('mock/',chosen,pack))
assert(chosen.aircraftPreset==0 and chosen.aircraftPhysics.bodyMassKg==customMass and files['mock/aircraft-preset.txt']:match('^0 '))
assert(settings.selectAircraftPreset('mock/',chosen,pack,1))
local changed=profiles.defaults();changed['physics.cameraMassKg']=.17
files['mock/aircraft-profile.txt']=assert(profiles.serialize(changed))
local externallySaved={};assert(settings.loadAircraft('mock/',externallySaved,{}))
assert(externallySaved.aircraftPreset==0 and externallySaved.aircraftPhysics.cameraMassKg==.17,
    'saving a custom/imported profile while the game is closed must supersede an older build selection')
-- A delayed helper notification resolves the newest saved choice, not the id
-- from an earlier closed-game selection. It never writes either preference.
files['mock/aircraft-profile.txt']=customText
assert(settings.selectAircraftPreset('mock/',chosen,pack,3))
local latest=files['mock/aircraft-preset.txt'];local savedChoice=assert(settings.savedAircraftChoice('mock/',chosen,pack))
local closedStart,closedPack={},{};assert(settings.loadAircraft('mock/',closedStart,closedPack))
assert(closedStart.aircraftPreset==3 and closedPack.capacity==3000)
assert(settings.applySavedAircraftChoice(savedChoice,chosen,pack)and chosen.aircraftPreset==3)
assert(settings.applySavedAircraftChoice(assert(settings.savedAircraftChoice('mock/',chosen,pack)),chosen,pack))
assert(files['mock/aircraft-preset.txt']==latest and files['mock/aircraft-profile.txt']==customText)
files['mock/aircraft-preset.txt']='1 00000000\n';local untouched=chosen.aircraftPhysics
assert(not settings.savedAircraftChoice('mock/',chosen,pack)and chosen.aircraftPhysics==untouched)
files['mock/aircraft-preset.txt']=latest;files['mock/aircraft-profile.txt']='bad custom'
assert(not settings.savedAircraftChoice('mock/',chosen,pack)and chosen.aircraftPhysics==untouched)
files={}
local noFile={speed_preset=1,camera_tilt=37,thrust_to_weight=6.5,roll_rate=777,
    rates={model='ACTUAL',roll={rcRate=11,superRate=78,expo=12,limit=900}},
    aircraftPhysics={enabled=true,bodyMassKg=.31,batteryMassKg=.2,cameraMassKg=.08},
    experiments={wind={enabled=true,speed=3.25}}}
local noFilePack={enabled=false,capacity=1800,cells=4}
assert(settings.selectAircraftPreset('mock/',noFile,noFilePack,2))
assert(settings.selectAircraftPreset('mock/',noFile,noFilePack,0))
assert(noFile.speed_preset==1 and noFile.camera_tilt==37 and noFile.thrust_to_weight==6.5 and noFile.roll_rate==777
    and noFile.rates.model=='ACTUAL'and noFile.rates.roll.rcRate==11 and noFile.rates.roll.limit==900
    and noFile.aircraftPhysics.enabled and noFile.aircraftPhysics.bodyMassKg==.31 and noFile.aircraftPhysics.batteryMassKg==.2
    and noFile.experiments.wind.enabled and noFile.experiments.wind.speed==3.25
    and noFilePack.enabled==false and noFilePack.capacity==1800 and noFilePack.cells==4,
    'without a profile file, returning to Custom must restore the actual prior configuration')
io.open=rawOpen
for _,speed in ipairs({0,.25,.75})do
    local old=snapshot:gsub('speed_preset=2\n','speed_preset='..speed..'\n')
    assert(profiles.parse(old).speed_preset==1,'saved v1 sub-1 speed migrates without losing assembly')
    assert(settings.parse(speed..' 25\n')==1,'saved basic speed migrates in memory')
end
assert(not profiles.parse(snapshot:gsub('speed_preset=2\n','speed_preset=-1\n')))
local below=profiles.defaults();below.speed_preset=.99;assert(not profiles.validate(below))
print('PASS official Actual/Betaflight fixtures, safe CLI allowlist, complete aircraft presets/roundtrip and invalid snapshot preservation')
print('PASS explicit in-game build selection, restart, custom restoration and failed-write preservation')
