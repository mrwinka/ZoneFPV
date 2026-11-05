-- Actual main over the established UE lifecycle adapter, with real gameplay
-- modules. Wrappers observe calls without replacing their implementations.
ZONEFPV_LIFECYCLE_FIXTURE_ONLY=true
local f=dofile('tests/lifecycle_test.lua');ZONEFPV_LIFECYCLE_FIXTURE_ONLY=nil
local originalDofile,originalOpen=dofile,io.open
local on='0 0 0 0 1 1 1 1 0'
local off='0 0 0 0 0 1 1 1 0'
local frame,expected,configured,events,menuOpen,execute,session,combat,collisions,pipelineViolation
local function gate(kind,s)
    if arg[2]~='command'and configured~=frame then pipelineViolation='actual main must configure damage before '..kind end
    assert(s.combat.enabled==expected and s.combat.damageOptions.droneHP==expected,
        'actual '..kind..' must observe this frame master')
    events[#events+1]=kind
end
local function instrument(path)
    if path=='mod/Scripts/main.lua'and arg[1]then
        local h=assert(originalOpen(arg[1],'rb'));local text=h:read('*a');h:close()
        return assert(load(text,'@mod/Scripts/main.lua'))()
    end
    local module=originalDofile(path)
    if path:match('[/\\]drone_combat%.lua$')then
        combat=module
        local start,configure=module.start,module.configure
        module.start=function(s,...)
            session=s;return start(s,...)
        end
        module.configure=function(s,opts)
            local result=configure(s,opts);configured=frame
            events[#events+1]='configure';return result
        end
    elseif path:match('[/\\]world_experiments%.lua$')then
        local new=module.new
        module.new=function(...)
            local api=new(...);local update=api.update
            api.update=function(self,s,...)
                gate('hazards',s);return update(self,s,...)
            end
            return api
        end
    elseif path:match('[/\\]drone_collision%.lua$')then
        local begin=module.beginFrame
        module.beginFrame=function(s,...)
            gate('physics',s);return begin(s,...)
        end
        for _,name in ipairs({'trace','traceAssembly'})do
            local trace=module[name]
            module[name]=function(system,s,...)
                gate('collide',s);collisions=collisions+1;return trace(system,s,...)
            end
        end
    elseif path:match('[/\\]pda_menu%.lua$')then
        local new=module.new
        module.new=function(args)
            execute=args.execute;local api=new(args)
            -- Native menu-open state is the only UI adapter in this test.
            api.update=function()return menuOpen end
            return api
        end
    end
    return module
end
local function step(dt)
    frame=frame+1;events={};configured=nil
    f.advance(dt or .02)
    assert(not pipelineViolation,pipelineViolation)
end
local ok,why=pcall(function()
    for _,alternate in ipairs({false,true})do for _,noclip in ipairs({false,true})do
        frame=0;expected=true;events={};configured=nil;menuOpen=false;execute=nil;session=nil;collisions=0;pipelineViolation=nil
        dofile=instrument
        f.reset({alternate=alternate,noclip=noclip,reactionFixture=true,experiments='1 '..on})
        dofile=originalDofile
        frame=frame+1;f.toggle()
        assert(not pipelineViolation,pipelineViolation)
        assert(session and session.combat and f.state().pc.view==f.state().camera,'actual main must enter FPV')
        assert(session.combat.carrier==not alternate,'actual combatOptions must derive carrier from ALT, independently of noclip')
        if alternate then
            assert(not session.combat.proxy and not session.npcAnchor,'ALT must create neither moving combat proxy nor streaming anchor')
        else assert(session.combat.proxy,'ordinary reaction must still acquire its body proxy')end

        menuOpen=true;step()
        assert(session.inputPaused,'exercise actual main menu-paused flight')
        local before=#events;session.combat.pendingHits={{amount=19,kind='bullet'}}
        expected=false
        assert(execute('FPVExperiments '..off),'actual command must accept OFF while menu-paused')
        assert(#events==before+1 and events[#events]=='configure'and not session.combat.enabled,
            'actual FPVExperiments must configure immediately without waiting for flight resume')
        assert(#session.combat.pendingHits==0,'paused command must discard pre-OFF callbacks immediately')
        assert(f.state().pc.view==f.state().camera,'unchanged reaction must not exit FPV')
        step();assert(session.inputPaused and events[1]=='configure','paused frame must retain current master before hazards')
        assert(execute('FPVExperiments '..on)and session.combat.enabled,'ON also synchronizes without resuming flight')
        expected=true;menuOpen=false;step();step(.05)
        assert(events[1]=='configure','actual frame pipeline must synchronize before any consumers')
        local hazards,physics=false,false
        for _,event in ipairs(events)do hazards=hazards or event=='hazards';physics=physics or event=='physics'end
        assert(hazards and physics,'exercise actual hazard and fixedstep collision pipeline')
        if noclip then assert(collisions==0,'noclip must still skip collision queries')
        else assert(collisions>0,'ordinary flight must execute actual collide closure and queries')end
        if alternate then assert(not session.combat.proxy and not session.npcAnchor,'ALT cannot acquire a delayed moving proxy')end
        f.toggle();f.restored();f.cleanup()
    end end
end)
dofile=originalDofile;f.cleanup();assert(ok,why)
print('PASS actual main command synchronizes master during paused PDA, frame precedes hazards/collide, four ALT/noclip carrier combinations and exact exit restoration')
