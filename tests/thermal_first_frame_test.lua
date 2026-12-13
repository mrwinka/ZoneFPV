-- Real main flight/vision routing with an injected native boundary.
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
        function v.dedicated(mode,s)return mode==3 and not (s and s.compatibleThermal)end
        function v.applied(s,mode)
            if mode==0 then return not s.vision end
            return s.vision and s.vision.mode==mode and a.stage=='active'
        end
        function v.apply(s,mode)
            a.session=s
            if s.vision and s.vision.mode==mode then return true end
            if v.dedicated(mode,s) then
                a.entryClock=f.state().clock;a.updates=0;a.generations=a.generations+1
                s.vision={native=true,mode=mode};a.owned=true;a.stage='begin'
            elseif mode==0 then s.vision=nil;a.owned=false;a.stage='idle'
            else s.vision={mode=mode};a.owned=false;a.stage='active'end
            return true
        end
        function v.update(s)
            if not s.vision or not s.vision.native then return end
            assert(f.state().pc.view==s.camera,'native scope requires actual staged selected camera')
            local scope=a.options.scope(s)
            if f.state().clock>a.entryClock then assert(scope and scope.session==s)else assert(scope==nil)end
            a.updates=a.updates+1
            if a.failure then a.stage='unavailable'
            elseif a.ready and scope then a.stage='active'end
        end
        function v.useCompatibleMode(s,mode)
            if a.stage~='unavailable' then return end
            a.fallbacks=(a.fallbacks or 0)+1;s.compatibleThermal=true;s.vision=nil;v.apply(s,mode)
        end
        function v.nativeStatus()return {state=a.stage,active=a.stage=='active',cameraRowRemoved=a.stage=='idle'}end
        function v.pendingExit()return a.owned==true end
        function v.stop()a.stopped=(a.stopped or 0)+1;a.stage='restore';a.cleanup=0;return true end
        function v.pump(s)
            assert(a.options.scope(s),'cleanup retains fresh staged camera scope')
            a.cleanup=a.cleanup+1
            if a.cleanup>=2 then a.stage='idle';a.owned=false end
        end
        function v.restore(s)
            if s.vision and not s.vision.native then a.compatibleRestored=true end
            s.vision=nil
        end
        function v.restoreTargets()end
        function v.abandon(s)a.abandoned=a.abandoned+1;a.owned=false;if s then s.vision=nil end end
        return v
    end
    if path:match('[/\\]player_double%.lua$')then return {
        start=function()a.doubles=a.doubles+1 end,
        update=function()end,restore=function()end,abandon=function()end}end
    if path:match('[/\\]drone_weapons%.lua$')then return {
        start=function()a.payloads=a.payloads+1;return {}end,
        update=function()end,clear=function()end,prepare=function()end}end
    if path:match('[/\\]telemetry%.lua$')then return {new=function()return function(_,s)
        if s then assert(s.entryPresented);a.presentations=a.presentations+1 end
    end end}end
    if path:match('[/\\]main%.lua$')then
        local find=FindAllOf
        FindAllOf=function(name,...)
            if name=='CameraManager'then a.warmLookups=(a.warmLookups or 0)+1 end
            return find(name,...)
        end
        if a.cameraClassFallback then
            local static=StaticFindObject
            local class={IsValid=function()return true end,GetFullName=function()return 'Object /Script/Engine:CameraActor'end}
            StaticFindObject=function(name)
                if name=='/Script/Engine.CameraActor'then return nil end
                if name=='/Script/Engine.Default__CameraActor'then
                    a.resolvedCameraClass=true
                    return {IsValid=function()return true end,GetClass=function()return class end}
                end
                return static(name)
            end
        end
    end
    return originalDofile(path)
end
local function input(focused,menu)
    seq=seq+1;f.input(string.format('2 %d 100000 1 %d 32767 32767 0 32767 0 0 0 %d %d',seq,focused==false and 0 or 1,menu and 1 or 0,seq))
end
local function tick(focused,menu)input(focused,menu);f.tick()end
local function start(mode,cameraClassFallback)
    f.cleanup();seq=0;a={mode=mode or 3,generations=0,doubles=0,payloads=0,presentations=0,abandoned=0}
    a.cameraClassFallback=cameraClassFallback
    dofile=instrument;local ok,why=pcall(f.reset,{resources={ram=4000,commit=8000}});dofile=originalDofile;assert(ok,why)
    input();f.toggle();return a.session
end
local function drained()tick();tick();f.restored();assert(f.state().destroyed==1)end
local function stop()input();f.advance(.65);input();f.toggle()end
local n=0
local function test(name,fn)fn();n=n+1;originalPrint('PASS '..name)end
print=function()end
local ok,why=pcall(function()
    test('thermal entry presents FPV immediately and activates the effect on a later EngineTick',function()
        local s=start()
        assert((a.warmLookups or 0)==0,'Dedicated thermal prewarm must not globally search for a player LUT CameraManager it will never use')
        assert(s.entryPresented and a.stage=='begin' and a.generations==1)
        for _=1,5 do tick()end
        assert(a.doubles==1 and a.payloads==1 and a.presentations>0 and a.stage=='begin')
        a.ready=true;tick();tick()
        assert(s.visionApplied==3 and a.doubles==1 and a.payloads==1)
        assert(a.options.scope(s)==nil,'EngineTick authority must close after callback')
    end)
    test('normal FPV retains immediate entry without native readiness wait',function()
        local s=start(0);assert(s.entryPresented and a.generations==0 and a.doubles==1 and a.payloads==1)
    end)
    test('engine class default object supplies the camera when direct class lookup fails',function()
        local s=start(3,true);assert(a.resolvedCameraClass and s.entryPresented and a.generations==1)
    end)
    test('toggle exits an active flight while the thermal palette is still preparing',function()
        start();stop();assert(a.stopped);drained()
        assert(a.doubles==1 and a.payloads==1)
    end)
    test('rapid toggles cannot restart a pending generation while cleanup owns its camera',function()
        start();stop();input();f.toggle();tick();f.restored()
        a.ready=true;tick();assert(a.generations==1 and a.payloads==1)
    end)
    test('a streaming stall during thermal startup leaves the existing flight in control',function()
        local s=start();input();f.advance(2);tick()
        assert(s.entryPresented and not a.stopped and a.doubles==1 and a.payloads==1)
    end)
    test('failed thermal preparation applies the compatible palette in the same flight',function()
        local s=start();a.failure=true;tick();tick()
        assert(a.fallbacks==1 and not a.stopped and s.entryPresented and a.payloads==1 and s.visionApplied==3)
    end)
    test('exit restores the compatible palette even with retained native bootstrap debt',function()
        local s=start();a.failure=true;tick();tick()
        s.nativeVisionDebt={state='debt',reason='quarantined retention'}
        stop();f.restored()
        assert(a.compatibleRestored and not s.vision)
    end)
    test('player death cancels before another native update',function()
        local s=start();local updates=a.updates;f.state().pawn.GetHP=function()return 0 end
        tick();assert(a.stopped and a.updates==updates and s.entryPresented);drained()
    end)
    test('external teleport preserves its new destination and cancels before native work',function()
        local s=start();local updates=a.updates;f.state().pawn.position={X=9000,Y=1000,Z=200}
        tick();f.restored();assert(a.updates==updates and a.abandoned>=1 and s.entryPresented)
        assert(f.state().pawn.position.X==9000 and f.state().pawn.position.Y==1000)
    end)
    test('owner replacement abandons without old native work',function()
        start();local updates=a.updates;f.replaceWorld();tick();assert(a.abandoned>=1 and a.updates==updates)
    end)
    test('three consecutive flights each activate their own thermal generation',function()
        start();for generation=1,3 do
            local s=a.session;assert(s.entryPresented and a.stage=='begin')
            a.ready=true;tick();tick();assert(s.visionApplied==3 and a.generations==generation)
            stop();tick();tick();f.restored()
            if generation<3 then a.ready=false;input();f.advance(.65);input();f.toggle()end
        end
        assert(a.doubles==3 and a.payloads==3 and a.abandoned==0)
    end)
end)
f.cleanup();dofile=originalDofile;print=originalPrint;assert(ok,why)
print('PASS all '..n..' flight and thermal presentation contracts')
