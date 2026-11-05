-- Real main prepare/present routing with an injected native boundary.
-- This proves ordering/cancellation only, never GPU pixels or cold engine time.
ZONEFPV_LIFECYCLE_FIXTURE_ONLY=true
local f=dofile('tests/lifecycle_test.lua')
ZONEFPV_LIFECYCLE_FIXTURE_ONLY=nil
local originalDofile,originalPrint=dofile,print
local a,seq
local function instrument(path)
    if path:match('[/\\]vision_settings%.lua$')then
        return {load=function()return a.mode end,save=function(_,mode)a.mode=tonumber(mode);return true,a.mode end}
    end
    if path:match('[/\\]vision%.lua$')then
        local v={needsTargets=function()return false end,clearPrewarm=function()end,prewarm=function()return true end}
        function v.configureThermal(options)a.options=options;v.nativeConfigured=true end
        function v.dedicated(mode)return mode==3 end
        function v.apply(s,mode)
            a.session=s;a.entryClock=f.state().clock;a.updates=0;a.generations=a.generations+1
            if mode==3 then s.vision={native=true};a.owned=true;a.stage='begin'
            else s.vision=nil;a.owned=false;a.stage='idle'end
            return true
        end
        function v.update(s)
            if not s.vision then return end
            assert(f.state().pc.view==s.camera,'native scope requires actual staged selected camera')
            local scope=a.options.scope(s)
            if f.state().clock>a.entryClock then assert(scope and scope.session==s)else assert(scope==nil)end
            a.updates=a.updates+1
            if a.failure then a.stage='unavailable'
            elseif a.ready and scope then a.stage='active'end
        end
        function v.nativeStatus()return {state=a.stage,active=a.stage=='active',cameraRowRemoved=a.stage=='idle'}end
        function v.pendingExit()return a.owned==true end
        function v.stop()a.stopped=(a.stopped or 0)+1;a.stage='restore';a.cleanup=0;return true end
        function v.pump(s)
            assert(a.options.scope(s),'cleanup retains fresh staged camera scope')
            a.cleanup=a.cleanup+1
            if a.cleanup>=2 then a.stage='idle';a.owned=false end
        end
        function v.restore(s)s.vision=nil end
        function v.restoreTargets()end
        function v.abandon(s)a.abandoned=a.abandoned+1;a.owned=false;if s then s.vision=nil end end
        return v
    end
    if path:match('[/\\]player_double%.lua$')then return {
        start=function(s)assert(not s.thermalEntryPending or a.stage=='active');a.doubles=a.doubles+1 end,
        update=function()end,restore=function()end,abandon=function()end}end
    if path:match('[/\\]drone_weapons%.lua$')then return {
        start=function()a.payloads=a.payloads+1;return {}end,
        update=function()end,clear=function()end,prepare=function()end}end
    if path:match('[/\\]telemetry%.lua$')then return {new=function()return function(_,s)
        if s then assert(s.entryPresented and a.stage=='active'or a.mode==0,'OSD cannot present unready thermal');a.presentations=a.presentations+1 end
    end end}end
    if path:match('[/\\]main%.lua$')then
        local find=FindAllOf
        FindAllOf=function(name,...)
            if name=='CameraManager'then a.warmLookups=(a.warmLookups or 0)+1 end
            return find(name,...)
        end
    end
    return originalDofile(path)
end
local function input(focused,menu)
    seq=seq+1;f.input(string.format('2 %d 100000 1 %d 32767 32767 0 32767 0 0 0 %d %d',seq,focused==false and 0 or 1,menu and 1 or 0,seq))
end
local function tick(focused,menu)input(focused,menu);f.tick()end
local function start(mode)
    f.cleanup();seq=0;a={mode=mode or 3,generations=0,doubles=0,payloads=0,presentations=0,abandoned=0}
    dofile=instrument;local ok,why=pcall(f.reset,{resources={ram=4000,commit=8000}});dofile=originalDofile;assert(ok,why)
    input();f.toggle();return a.session
end
local function drained()tick();tick();f.restored();assert(f.state().destroyed==1)end
local n=0
local function test(name,fn)fn();n=n+1;originalPrint('PASS '..name)end
print=function()end
local ok,why=pcall(function()
    test('thermal entry preserves normal HUD and pose until native activation, then presents once',function()
        local s=start();local state=f.state()
        assert((a.warmLookups or 0)==0,'Dedicated thermal prewarm must not globally search for a player LUT CameraManager it will never use')
        assert(s and s.thermalEntryPending and not s.entryPresented)
        assert(a.doubles==0 and a.payloads==0 and a.presentations==0 and state.hud.opacity==.75 and state.hud.visibility==0)
        assert(s.camera.position.X==s.origin.x*100 and s.camera.position.Z==s.origin.z*100)
        local before=s.flight.p.z;for _=1,5 do tick()end
        assert(s.thermalEntryPending and s.flight.p.z==before and a.doubles==0 and a.payloads==0 and a.presentations==0)
        a.ready=true;tick();assert(s.entryPresented and not s.thermalEntryPending and a.doubles==1 and a.payloads==1)
        tick();assert(a.presentations>0 and a.doubles==1 and a.payloads==1)
        assert(a.options.scope(s)==nil,'EngineTick authority must close after callback')
    end)
    test('normal FPV retains immediate entry without native readiness wait',function()
        local s=start(0);assert(s.entryPresented and not s.thermalEntryPending and a.doubles==1 and a.payloads==1)
    end)
    test('second toggle during pending thermal entry cancels without presentation or payload',function()
        local s=start();input();f.toggle();assert(a.stopped and not s.entryPresented);drained()
        assert(a.payloads==0 and a.doubles==0 and a.presentations==0)
    end)
    test('rapid toggles cannot restart a pending generation while cleanup owns its camera',function()
        local s=start();input();f.toggle();input();f.toggle();tick();f.restored()
        assert(a.generations==1 and not s.entryPresented and a.payloads==0)
        a.ready=true;tick();assert(a.generations==1 and a.payloads==0)
    end)
    test('bounded preparation timeout returns control without presenting or flight work',function()
        local s=start();s.thermalEntryStarted=f.state().clock-31;tick();assert(a.stopped and not s.entryPresented)
        drained();assert(a.payloads==0 and a.presentations==0)
    end)
    test('focus and menu cancellation do not later auto-present',function()
        for _,menu in ipairs({false,true})do
            local s=start();tick(not not menu,menu);assert(a.stopped and not s.entryPresented);drained()
            a.ready=true;tick();assert(a.presentations==0 and a.payloads==0)
        end
    end)
    test('failed selected thermal preparation returns controls without normal FPV fallback',function()
        local s=start();a.failure=true;tick();assert(a.stopped and not s.entryPresented);drained();assert(a.payloads==0)
    end)
    test('pending player death cancels before another native update',function()
        local s=start();local updates=a.updates;f.state().pawn.GetHP=function()return 0 end
        tick();assert(a.stopped and a.updates==updates and not s.entryPresented);drained()
    end)
    test('pending external teleport preserves its new destination and cancels before native work',function()
        local s=start();local updates=a.updates;f.state().pawn.position={X=9000,Y=1000,Z=200}
        tick();f.restored();assert(a.updates==updates and a.abandoned>=1 and not s.entryPresented)
        assert(f.state().pawn.position.X==9000 and f.state().pawn.position.Y==1000)
    end)
    test('pending owner replacement abandons without old native work',function()
        local s=start();local updates=a.updates;f.replaceWorld();tick();assert(a.abandoned>=1 and a.updates==updates and not s.entryPresented,'abandon='..a.abandoned..' updates='..a.updates..'/'..updates)
    end)
    test('three consecutive entries each await their own active generation',function()
        start();for generation=1,3 do
            local s=a.session;assert(s.thermalEntryPending and not s.entryPresented)
            a.ready=true;tick();assert(s.entryPresented and a.generations==generation)
            input();f.advance(.65);input();f.toggle();tick();tick();f.restored()
            if generation<3 then a.ready=false;input();f.advance(.65);input();f.toggle()end
        end
        assert(a.doubles==3 and a.payloads==3 and a.abandoned==0)
    end)
end)
f.cleanup();dofile=originalDofile;print=originalPrint;assert(ok,why)
print('PASS all '..n..' actual main first thermal presentation contracts; no target execution')
