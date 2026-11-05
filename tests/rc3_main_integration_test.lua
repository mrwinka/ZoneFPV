-- Actual main/module adapter contracts. Native mocks do not prove game pixels
-- or certify the approximate aircraft/battery models against a real airframe.
ZONEFPV_LIFECYCLE_FIXTURE_ONLY=true
local f=dofile('tests/lifecycle_test.lua')
ZONEFPV_LIFECYCLE_FIXTURE_ONLY=nil
local originalDofile,originalPrint=dofile,print
local profiles=dofile('mod/Scripts/aircraft_profiles.lua')
local active
local function instrument(path)
    assert(not path:match('flight_journal%.lua$'),'removed journal module must never load')
    local m=originalDofile(path)
    if not active then return m end
    local name=path:match('([^/\\]+)$')
    if name=='config.lua'then active.cfg=m
    elseif name=='pda_menu.lua'then
        local new=m.new;m.new=function(args)
            active.command,active.snapshot=args.execute,args.snapshot
            return new(args)
        end
    elseif name=='world_experiments.lua'then
        local new=m.new;m.new=function(...)
            local model=new(...);local begin,update=model.begin,model.update
            model.begin=function(self,s,...)
                active.session=s;return begin(self,s,...)
            end
            model.update=function(self,...)
                active.worldUpdates=(active.worldUpdates or 0)+1;return update(self,...)
            end
            return model
        end
    elseif name=='flight_settings.lua'then
        local load,reload=m.loadAircraft,m.reloadAircraft
        m.loadAircraft=function(root,cfg,battery)
            active.initialBattery=battery.capacity
            assert(cfg.speed_preset==2,'ordinary config must load before aircraft overrides')
            local open=io.open
            io.open=function(path,mode)
                if path:find('aircraft-preset.txt',1,true)then
                    if mode=='rb'then
                        if not active.options.aircraftPreset then return nil end
                        return{read=function()return active.options.aircraftPreset end,close=function()return true end}
                    end
                    return{write=function(_,text)active.options.aircraftPreset=text;active.options.aircraftPresetWrites=(active.options.aircraftPresetWrites or 0)+1;return true end,close=function()return true end}
                end
                return open(path,mode)
            end
            return load(root,cfg,battery)
        end
        m.reloadAircraft=function(...)
            local state=f.state()
            assert(state.pc.view==state.pawn and not state.pawn.disabled and state.pc.move==0,
                'full profile application must follow FPV teardown')
            active.reloads=(active.reloads or 0)+1
            return reload(...)
        end
    elseif name=='wind.lua'or name=='flight_journal.lua'then
        local new=m.new;m.new=function(...)
            local key=name=='wind.lua'and 'windCreates'or 'journalCreates'
            active[key]=(active[key]or 0)+1
            local model=new(...)
            if name=='flight_journal.lua'then active.journal=model end
            return model
        end
    elseif name=='flight.lua'then
        local advance,collide=m.advance,m.collide
        m.advance=function(s,u,cfg,...)
            active.lastInput=u;active.lastWind=cfg.aircraftPhysics and cfg.aircraftPhysics.wind
            return advance(s,u,cfg,...)
        end
        m.collide=function(s,p,n,restitution,friction,preset,contact)
            active.contactArgument=contact
            return collide(s,p,n,restitution,friction,preset,contact)
        end
    elseif name=='drone_collision.lua'then
        local contact=m.contact;m.contact=function(hit,p,n,radius)
            active.contacts=(active.contacts or 0)+1
            local traces=f.state().traces
            local value=contact(hit,p,n,radius);active.contactResult=value
            assert(f.state().traces==traces,'contact conversion must not add native sweep calls')
            return value
        end
    end
    return m
end
local function start(profile,options)
    f.cleanup();active={sequence=0}
    options=options or{}
    if profile then options.aircraftProfile=assert(profiles.serialize(profile))end
    active.options=options
    dofile=instrument
    local ok,reason=pcall(f.reset,options)
    dofile=originalDofile;assert(ok,reason)
    return active
end
local function fresh(yaw)
    active.sequence=active.sequence+1
    f.input(string.format('1 %d 100000 1 1 32767 32767 0 %d 0 0 0 %d',active.sequence,yaw or 32767,active.sequence))
end
local function step(count,yaw)
    for _=1,count or 1 do fresh(yaw);f.tick()end
end
local function untilState(predicate,limit,yaw)
    for _=1,limit or 600 do if predicate()then return end;step(1,yaw)end
    assert(predicate(),'expected state transition did not arrive')
end
local function fields(line)
    local values={};for token in(line or''):gmatch('%S+')do values[#values+1]=tonumber(token)end;return values
end
local function pose(s)
    local r={};for _,key in ipairs({'p','v','q','omega'})do for name,value in pairs(s.flight[key])do r[key..name]=value end end
    r.thrust=s.flight.thrust;return r
end
local function assertPose(a,b)
    for key,value in pairs(a)do assert(b[key]==value,'OFF profile changed legacy '..key)end
end
print=function(text)
    if active and type(text)=='string'and text:find('Aircraft profile:',1,true)then
        active.entryDiagnostics=active.entryDiagnostics or{};active.entryDiagnostics[#active.entryDiagnostics+1]=text
    end
end -- Keep other expected mock diagnostics out of the focused transcript.
local ok,why=pcall(function()
    local baseline=start();fresh();f.toggle();step(20,50000)
    assert(not baseline.cfg.experiments and not baseline.cfg.aircraftPhysics)
    assert(not baseline.windCreates and not baseline.journalCreates and not baseline.options.journalWrites)
    assert(not baseline.session.radio.experimental and not baseline.session.flight.controlLost)
    local oldPose=pose(baseline.session)
    local off=profiles.defaults();off['battery.enabled']=0
    local disabled=start(off);fresh();f.toggle();step(20,50000)
    assertPose(oldPose,pose(disabled.session))
    assert(not disabled.windCreates and not disabled.journalCreates and not disabled.options.journalWrites)
    assert(not disabled.session.radio.experimental and not disabled.session.flight.controlLost)
    originalPrint('PASS actual main: absent/OFF profile preserves exact legacy flight and allocates no wind/journal model')

    local windOnly=profiles.defaults();windOnly['battery.enabled']=0;windOnly['wind.enabled']=1
    windOnly['wind.speed']=4;windOnly['wind.heading']=90;windOnly['wind.gust']=0
    local independent=start(windOnly);fresh();f.toggle();step(20)
    assert(independent.windCreates==1 and not independent.cfg.aircraftPhysics.enabled
        and not independent.session.flight.aircraftPhysics and independent.session.flight.v.y>0,
        'wind alone must affect air-relative drag without enabling the inertia model')
    assert(independent.lastWind.enabled and independent.lastWind.y==4)
    originalPrint('PASS actual main: independent wind changes air-relative drag while inertia/torque experiment remains OFF')

    local p=profiles.defaults()
    p['physics.enabled']=1;p['rates.model']=1;p['battery.enabled']=1;p['battery.capacity']=1200;p['battery.cells']=4
    p['wind.enabled']=1;p['wind.speed']=4;p['wind.heading']=90;p['wind.gust']=0
    p['link.enabled']=1;p['link.videoDropEvery']=2;p['link.videoDropFor']=.12
    p['link.controlDropEvery']=4;p['link.controlDropFor']=.12;p['link.recoverSeconds']=.08
    p['journal.enabled']=1;p['journal.flushSeconds']=2;p['journal.sampleHz']=2;p['journal.maxSamples']=32
    p['journal.maxBytes']=16384;p['journal.maxFiles']=2
    local c=start(p,{battery='1 0 900 6'});fresh();f.toggle()
    local s=c.session;local epoch=s.experimentEpoch;local model=s.radio.model
    assert(not s.journal and not c.journalCreates and not c.options.journalOpens and not c.cfg.experiments.journal,'legacy enabled journal fields must not allocate or open telemetry')
    assert(c.initialBattery==900 and s.battery.capacity==1200 and s.battery.cells==4 and s.battery.enabled,
        'complete profile must override already loaded ordinary battery preferences')
    assert(c.cfg.rates.model=='ACTUAL'and c.windCreates==1 and not c.journalCreates)
    step(20,50000)
    assert(c.lastWind==c.cfg.aircraftPhysics.wind and math.abs(c.lastWind.x)<1e-10 and c.lastWind.y==4,
        'main must pass wind in world m/s without centimetre or speed-preset multiplication')
    assert(s.flight.v.y>0,'wind must enter actual experimental drag/integration')
    local priorWind=s.wind.elapsed;local priorLink=model.elapsed
    fresh(50000);f.advance(.2)
    assert(math.abs(s.wind.elapsed-priorWind-.2)<1e-10 and math.abs(model.elapsed-priorLink-.2)<1e-10,'bounded long frames must not slow link/gust clocks')
    local windTime=s.wind.elapsed;local linkTime=model.elapsed
    fresh();f.input(string.format('1 %d 100000 1 0 32767 32767 65535 65535 0 0 0 %d',c.sequence,c.sequence));f.tick()
    assert(s.wind.elapsed==windTime and model.elapsed==linkTime,
        'focus hold must freeze all experiment clocks')
    step(2,50000)
    untilState(function()return s.radio.videoLost end,300,50000)
    assert(not s.radio.controlLost and not s.radio.lost and not s.flight.linkLost and f.state().pc.view==s.camera,
        'video-only loss must preserve controller, motors and active FPV')
    local packet=fields(f.state().telemetry)
    assert(#packet==36 and packet[1]==6 and packet[3]==1 and packet[16]==1,
        'video loss must reach the existing v6 OSD visual flag without a protocol change')
    assert(not s.flight.controlLost and s.flight.aircraftPhysics.motorsAvailable)
    untilState(function()return not s.radio.videoLost end,100,50000)
    assert(s.radio.model==model and s.experimentEpoch==epoch and s.radio.videoRecoveries==1)
    assert(fields(f.state().telemetry)[16]==0,'video recovery must clear visual loss immediately')
    originalPrint('PASS actual main: SI wind, focus clock hold, independent video loss/OSD static/recovery in the same session')

    untilState(function()return s.radio.controlLost end,300,50000)
    assert(not s.radio.lost and not s.flight.linkLost and s.flight.controlLost and s.flight.thrust==0)
    assert(not s.flight.aircraftPhysics.motorsAvailable and f.state().pc.view==s.camera)
    assert(c.lastInput.roll==0 and c.lastInput.pitch==0 and c.lastInput.yaw==0 and c.lastInput.throttle==0)
    local lostFlight=s.flight
    f.state().keys[120]();step()
    assert(s.flight==lostFlight,'recenter cannot rescue a temporarily lost control link')
    untilState(function()return not s.radio.controlLost end,100,50000)
    assert(s.flight==lostFlight and not s.flight.controlLost and s.radio.model==model and not s.radio.lost)
    s.flight.aircraftPhysics.damage=.37;s.flight.aircraftPhysics.contactCount=123;s.flight.aircraftPhysics.lastImpactTime=999
    local oldFlight=s.flight;local oldBattery=s.battery
    f.state().keys[120]();step()
    assert(s.flight~=oldFlight and s.flight.battery==oldBattery and s.flight.aircraftPhysics.damage==.37)
    assert(s.flight.aircraftPhysics.contactCount==0 and s.flight.aircraftPhysics.lastImpactTime==-math.huge)
    assert(s.flight.omega.x==0 and s.flight.omega.y==0 and s.flight.omega.z==0,
        'recenter carries wear, not old rates, body/contact cooldown or actuator state')
    assert(s.radio.model==model and not s.journal and s.experimentEpoch==epoch)
    assert(not c.options.journalOpens and not c.options.journalWrites,'removed journal cannot write during loss/recovery/recenter')
    originalPrint('PASS actual main: control loss coasts/stops motors, recovers, and recenter carries only wear while preserving link epoch without journal I/O')

    assert(c.command('FPVSettings 3.5 35'))
    assert(c.cfg.aircraftProfile.speed_preset==3.5 and c.cfg.aircraftProfile.camera_tilt==35)
    assert(c.command('FPVBattery 1 1800 4'))
    assert(c.cfg.aircraftProfile['battery.capacity']==1800 and c.cfg.aircraftBattery.capacity==1800)
    assert(model.closed and f.state().pc.view==f.state().pawn)
    assert(not c.options.journalOpens and not c.options.journalWrites,'exit must not open, flush or summarize a removed journal')
    -- Start a fresh aircraft, then apply another complete profile from the
    -- normal environment channel. The instrumented reload asserts exit order.
    step(70);fresh();f.toggle();local second=c.session
    assert(second~=s and second.experimentEpoch~=epoch and not second.journal)
    p.speed_preset=4;p['battery.capacity']=2000
    c.options.aircraftProfile=assert(profiles.serialize(p));fresh();f.command('910 aircraftreload 1')
    assert(c.reloads==1 and c.cfg.speed_preset==4 and c.snapshot().batterySettings.capacity==2000)
    assert(not second.journal and second.radio.model.closed and f.state().pc.view==f.state().pawn)
    local prior=c.cfg.aircraftProfile;c.options.aircraftProfile='ZoneFPVAircraft 1\ninvalid=1\n'
    assert(not c.command('FPVAircraftReload')and c.cfg.aircraftProfile==prior,'invalid reload leaves validated options intact')
    originalPrint('PASS actual main: basic settings sync, removed journal has zero I/O, fresh entry epoch and profile reload after teardown')

    local custom=profiles.defaults();custom['physics.bodyMassKg']=.42
    local build=start(custom);fresh();f.toggle();step(2)
    local customText=build.options.aircraftProfile;local baselineCalibration=build.snapshot().settings
    assert(build.command('FPVAircraftPreset 1'))
    assert(f.state().pc.view==f.state().pawn and build.cfg.aircraftPhysics.enabled
        and build.cfg.aircraftPhysics.bodyMassKg==.22 and build.snapshot().batterySettings.cells==4
        and build.snapshot().batterySettings.capacity==850 and build.options.aircraftPreset:match('^1 '))
    assert(build.options.aircraftProfile==customText,'PDA selection must not overwrite the custom/imported profile')
    assert(build.command('FPVAircraftPreset 3')and build.cfg.aircraftPhysics.bodyMassKg==.48
        and build.snapshot().batterySettings.capacity==3000)
    assert(build.command('FPVAircraftPreset 0')and build.cfg.aircraftPhysics.bodyMassKg==.42
        and not build.cfg.aircraftPhysics.enabled and build.options.aircraftPreset:match('^0 '))
    assert(not build.command('FPVAircraftPreset 4'))
    assert(build.snapshot().settings.profile==baselineCalibration.profile,'build selection must not remap controller calibration')
    assert(#build.entryDiagnostics==1 and build.entryDiagnostics[1]:find('mass_kg=0.694839',1,true)
        and build.entryDiagnostics[1]:find('dynamics=0',1,true),'one scalar diagnostic records the actual complete entry configuration')
    originalPrint('PASS actual main/PDA command: explicit build selection retires FPV, applies complete physics/pack and restores byte-preserved custom profile')

    -- Multiple delayed helper notifications have no obsolete id. Resolve the
    -- latest persisted choice, reject stale data before teardown, never write it.
    local writes=build.options.aircraftPresetWrites
    build.options.aircraftPreset=build.options.aircraftPreset:gsub('^0 ','3 ')
    local persisted=build.options.aircraftPreset
    fresh();f.toggle();step(2);local liveView=f.state().pc.view
    build.options.aircraftPreset='3 00000000\n'
    assert(not build.command('FPVAircraftPresetCurrent')and f.state().pc.view==liveView,
        'invalid saved choice cannot stop an active flight')
    build.options.aircraftPreset=persisted
    assert(build.command('FPVAircraftPresetCurrent')and f.state().pc.view==f.state().pawn
        and build.cfg.aircraftPreset==3 and build.snapshot().batterySettings.capacity==3000)
    assert(build.command('FPVAircraftPresetCurrent')and build.cfg.aircraftPreset==3)
    assert(build.options.aircraftPreset==persisted and build.options.aircraftPresetWrites==writes
        and build.options.aircraftProfile==customText and build.snapshot().settings.profile==baselineCalibration.profile)
    originalPrint('PASS actual main/helper command: delayed notifications use latest saved choice, stale stamps cannot exit, no preference write-back')

    local contactCase=start(p,{weaponsFixture={hit=true}});fresh();f.toggle();step()
    assert(contactCase.contacts and contactCase.contacts>0 and contactCase.contactArgument==contactCase.contactResult,
        'main must pass the pure existing-sweep contact conversion as collision argument seven')
    assert(f.state().traces>0,'contact metadata must come from the actual sweep adapter')
    step(210)
    local stale=contactCase.session;local retiredRadio=stale.radio.model
    assert(not stale.journal and not contactCase.options.journalOpens,'contact sampling must not revive retired telemetry')
    local nativeCalls=0;local state=f.state()
    for _,o in ipairs({state.pawn,state.movement,state.camera,state.hud,state.world})do
        for name,value in pairs(o)do if type(value)=='function'then o[name]=function()nativeCalls=nativeCalls+1;error('retired native call')end end end
    end
    local writes=contactCase.options.journalWrites or 0
    f.replaceWorld();step()
    assert(nativeCalls==0 and retiredRadio.closed)
    assert((contactCase.options.journalWrites or 0)==writes,'epoch retirement cancels without flushing telemetry')
    originalPrint('PASS actual main: optional contact metadata and epoch retirement close link without old UObject calls or removed journal I/O')
end)
dofile,print=originalDofile,originalPrint;f.cleanup()
assert(ok,why)
