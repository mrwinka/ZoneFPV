-- Actual main EngineTick/view/teardown route; injected vision boundary only.
ZONEFPV_LIFECYCLE_FIXTURE_ONLY=true
local f=dofile('tests/lifecycle_test.lua')
ZONEFPV_LIFECYCLE_FIXTURE_ONLY=nil
local originalDofile,originalPrint=dofile,print
local active
local function instrument(path)
    if path:match('[/\\]vision_settings%.lua$')then return {load=function()return 3 end}end
    if path:match('[/\\]resource_guard%.lua$')then
        local module=originalDofile(path);local create=module.new
        module.new=function(...)local g=create(...);active.resourceGuard=g;return g end
        return module
    end
    if path:match('[/\\]vision%.lua$')then
        local v={needsTargets=function()return false end,clearPrewarm=function()end,prewarm=function()return true end}
        function v.configureThermal(options)active.options=options;v.nativeConfigured=true end
        function v.dedicated(mode)return mode==3 end
        function v.applied(s)return s.vision~=nil end
        function v.apply(s)active.session=s;s.vision={native=true};active.owned=true;active.entryClock=f.state().clock;return true end
        function v.update(s)
            assert(f.state().pc.view==s.camera,'native bootstrap must follow actual SetViewTarget')
            local scope=active.options.scope(s)
            if f.state().clock>active.entryClock then assert(scope and scope.session==s,'fresh later EngineTick scope required')
            else assert(scope==nil,'entry Tick cannot immediately run writer RPC')end
            active.updates=active.updates+1
            if active.checkAdmission then active.checkAdmission(s)end
        end
        function v.pendingExit()return active.owned==true end
        function v.stop()active.stopped=true;active.stopCount=active.stopCount+1;return true end
        function v.pump(s)
            assert(f.state().pc.view==s.camera and s.pawn.disabled,'cleanup keeps exact FPV view/input lease')
            assert(active.options.scope(s),'cleanup must run inside actual native EngineTick route')
            active.pumps=active.pumps+1
            if active.debt then active.state='debt';return end
            if active.pumps==3 then active.owned=false;active.state='idle'end
        end
        function v.nativeStatus()return {state=active.state,reason='injected terminal debt'}end
        function v.restore(s)s.vision=nil;active.restores=active.restores+1 end
        function v.restoreTargets()end
        function v.abandon(s)if s and s.vision then active.abandons=active.abandons+1;active.owned=false;s.nativeVisionDebt={state=active.state};s.vision=nil end end
        return v
    end
    return originalDofile(path)
end
local sequence=0
local function input()sequence=sequence+1;f.input(string.format('1 %d 100000 1 1 32767 32767 0 32767 0 0 0 %d',sequence,sequence))end
local function tick()input();f.tick()end
local function start(options)
    f.cleanup();active={updates=0,pumps=0,stopCount=0,restores=0,abandons=0,state='active'};sequence=0
    dofile=instrument;local ok,why=pcall(f.reset,options);dofile=originalDofile;assert(ok,why)
    input();f.toggle();assert(active.session and active.updates>0)
    assert(active.options.scope(active.session)==nil,'private EngineTick gate must close after callback')
end
local function requestExit()input();f.advance(.65);input();f.toggle()end
print=function()end
local ok,why=pcall(function()
    start();requestExit();assert(active.stopped and active.pumps==0 and f.state().destroyed==0)
    local updates=active.updates;local position=active.session.flight.p.x
    tick();tick();assert(f.state().destroyed==0 and active.updates==updates and active.session.flight.p.x==position)
    tick();f.restored();assert(active.pumps==3 and active.restores==2 and active.abandons==0,'pumps/restores/abandons '..active.pumps..'/'..active.restores..'/'..active.abandons)
    originalPrint('PASS actual main: native boot follows selected FPV view on a later Tick; exit freezes flight and pumps cleanup before handoff')
    start();active.debt=true;requestExit();tick();f.restored();assert(active.abandons==1 and active.pumps==1 and active.session.nativeVisionDebt)
    originalPrint('PASS actual main: terminal cleanup debt returns control through explicit abandonment, never restored success')
    local resources={ram=4000,commit=8000};start({resources=resources});resources.commit=128;input();f.advance(.51);f.restored()
    assert(active.abandons==1 and active.pumps==0)
    originalPrint('PASS actual main: original256MB hard commit exit remains immediate and never waits for native cleanup')
    start();local before=active.pumps;f.replaceWorld();tick();assert(active.abandons>=1 and active.pumps==before)
    originalPrint('PASS actual main: owner/world loss abandons without native cleanup through saved camera context')
    start({resources={ram=4000,commit=8000}})
    local guard=active.resourceGuard;local poll=guard.poll;local previous=guard.sample.seq
    guard.poll=function()error('native publication unavailable')end
    active.checkAdmission=function(s)assert(not active.options.admit(s,true),'cached recent sample is not fresh allocation admission')end
    tick();assert(guard.sample.seq==previous)
    guard.poll=poll;active.checkAdmission=function(s)assert(active.options.admit(s,true),'new publication should admit healthy allocation')end
    tick();assert(guard.sample.seq>previous);active.checkAdmission=nil
    originalPrint('PASS actual main: every allocation admission requires a new resource sequence, including failed polls with recent cache')
    start();requestExit();input();f.advance(1.1);f.restored();assert(active.abandons==1 and active.pumps==0)
    originalPrint('PASS actual main: a new cleanup Tick stall abandons immediately before native work')
    start();requestExit();local gameplay=StaticFindObject('/Script/Engine.Default__GameplayStatics');local worldTime=gameplay.GetTimeSeconds
    gameplay.GetTimeSeconds=function(...)return worldTime(...)-1 end
    tick();f.restored();assert(active.abandons==1 and active.pumps==0)
    originalPrint('PASS actual main: cleanup world-time reversal preserves the immediate reset barrier')
    local recovered={ram=561,commit=2218,used=395001};start({resources=recovered})
    local recovery=active.resourceGuard;recovery.level=1;recovery.streamingLimited=true;recovery.memoryFallback=true
    active.checkAdmission=function(s)
        assert(recovery.level==1 and recovery.streamingLimited==true,'test must retain both real historical latches')
        assert(active.options.admit(s,false),'actual2218MB/561MB/54.8percent sample must pass thermal instantaneous admission')
        local seq=recovery.sample.seq;assert(active.options.admit(s,true)and recovery.sample.seq>seq)
        assert(recovery.level==1 and recovery.streamingLimited==true,'thermal admission must not reset world recovery policy')
    end
    tick();active.checkAdmission=nil
    originalPrint('PASS actual main: real2218commit561RAM395001objects admits despite historical level1/streaming latches, preserving both latches')
    active.checkAdmission=function(s)
        local sample=recovery.sample
        local function denied(key,value,reason)
            local before=sample[key];sample[key]=value
            local yes,why=active.options.admit(s,false);assert(yes==false and why==reason,why)
            sample[key]=before
        end
        denied('commit',255,'commit_below_256')
        local ampleCommit=sample.commit;sample.commit=2047;denied('ram',255,'physical_below_256');sample.commit=ampleCommit
        denied('known',false,'resource_sample_unknown')
        local freshPoll=recovery.poll;recovery.poll=function()error('no fresh publication')end
        denied('observed',f.state().clock-1,'resource_sample_not_advanced');recovery.poll=freshPoll
        denied('used',700000,'uobject_high_water')
        local oldLevel=recovery.level;recovery.level=2
        local yes,why=active.options.admit(s,false);assert(yes==false and why=='hard_resource_barrier');recovery.level=oldLevel
        local commit,ram=sample.commit,sample.ram;sample.commit=256;sample.ram=256
        assert(active.options.admit(s,false),'exact nonallocating thermal boundary must pass')
        sample.commit=511;assert(active.options.admit(s,false),'read/fields below the bounded allocation floor remain admitted')
        sample.commit,sample.ram=commit,ram
    end
    tick();active.checkAdmission=nil;assert(not active.options.admit(active.session,false),'outside EngineTick remains unavailable')
    originalPrint('PASS actual main: thermal nonalloc256 floor preserves physical/known/fresh/object97percent/hardlevel2 and original thread gate')
    local bounded={ram=256,commit=512,used=100000};start({resources=bounded})
    active.checkAdmission=function(s)
        assert(active.options.admit(s,true),'exact fixed thermal512MB allocation boundary passes')
        bounded.commit=511;local ok,reason=active.options.admit(s,true);assert(not ok and reason=='commit_below_512')
        assert(active.options.admit(s,false),'fresh511MB sample still permits guarded nonallocating work')
        bounded.commit=256;assert(active.options.admit(s,false),'exact hardfloor256 passes')
        bounded.commit=512
    end
    tick();active.checkAdmission=nil
    assert(active.resourceGuard.streamingLimited==true,'thermal admission cannot lower or clear the global streaming reserve')
    originalPrint('PASS actual main: fixed thermal512MB allocation floor is separate from unchanged global2048MB streaming policy')
    local physical={ram=196,commit=5239,used=405497};start({resources=physical})
    active.checkAdmission=function(s)
        assert(active.options.admit(s,false)and active.options.admit(s,true),'actual196RAM/5239commit sample admits fixed thermal work')
        physical.commit=2047;local yes,reason=active.options.admit(s,true);assert(not yes and reason=='physical_below_256')
        physical.commit=2048;assert(active.options.admit(s,true),'exact ample commit boundary admits')
        local sample=active.resourceGuard.sample;local observed=sample.observed;sample.observed=f.state().clock-1
        local freshPoll=active.resourceGuard.poll;active.resourceGuard.poll=function()error('no fresh publication')end
        local fresh,why=active.options.admit(s,false);assert(not fresh and why=='resource_sample_not_advanced')
        active.resourceGuard.poll=freshPoll;sample.observed=observed
        local known=sample.known;sample.known=false;local available,unknown=active.options.admit(s,false)
        assert(not available and unknown=='resource_sample_unknown');sample.known=known
        physical.used=700000;local objects,pressure=active.options.admit(s,true);assert(not objects and pressure=='hard_resource_barrier')
        physical.used=405497;local level=active.resourceGuard.level;active.resourceGuard.level=2
        local hard,barrier=active.options.admit(s,false);assert(not hard and barrier=='hard_resource_barrier');active.resourceGuard.level=level
        physical.commit=5239
    end
    tick();active.checkAdmission=nil
    assert(active.resourceGuard.streamingLimited==true,'physical-pressure thermal admission cannot clear the streaming latch')
    originalPrint('PASS actual main: physical196 admits fixed thermal only at ample2048commit with fresh known hard/object/context barriers intact')
    local realReentry={ram=1488,commit=4349,used=608547};start({resources=realReentry})
    active.checkAdmission=function(s)
        local guard=active.resourceGuard
        assert(guard.streamingLimited==true,'the actual84percent report must retain the world streaming gate')
        assert(active.options.admit(s,false)and active.options.admit(s,true),
            'actual608547/720896 with112349 free slots must admit the fixed sensor')
        local sample=guard.sample;sample.observed=f.state().clock-1
        local oldSequence=sample.seq
        assert(active.options.admit(s,false)and guard.sample.seq>oldSequence,
            'nonallocating pump refreshes a stale pre-scan sample before doing native work')
        realReentry.used=690000
        local allowed,reason=active.options.admit(s,true)
        assert(not allowed and reason=='uobject_fixed_reserve','allocation must retain32768 free slots')
        assert(active.options.admit(s,false),'noallocating pump may use existing sensor below unchanged97percent hard limit')
        realReentry.used=608547
        assert(guard.streamingLimited==true,'fixed thermal admission cannot clear the world streaming latch')
    end
    tick();active.checkAdmission=nil
    originalPrint('PASS actual main: actual failed reentry84percent sample admits fixed thermal; stale pre-scan sample renews;32768allocation reserve and unchanged world80percent gate remain')
end)
f.cleanup();dofile=originalDofile;print=originalPrint;assert(ok,why)
print('PASS all 12 actual main dedicated thermal integration routing contracts; no target execution')
