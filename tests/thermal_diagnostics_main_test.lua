-- Actual main EngineTick/session routing. Detailed transport/candidate guards
-- live in thermal_diagnostics_test.lua; no native export is invoked here.
ZONEFPV_LIFECYCLE_FIXTURE_ONLY=true
local f=dofile('tests/lifecycle_test.lua')
ZONEFPV_LIFECYCLE_FIXTURE_ONLY=nil
local originalDofile,originalPrint=dofile,print
local active
local function instrument(path)
    if path:match('[/\\]thermal_diagnostics%.lua$')then
        return {new=function(_,port)
            active.port=port
            local model={phase=nil}
            function model:arm(session,serial)
                assert(port.inEngineTick(),'arm must run inside actual pump scope')
                assert(port.currentSession()==session and port.sameOwner(session.ownerContext,port.currentOwner()))
                assert(f.state().pc.view==session.camera,'arm must follow successful SetViewTarget')
                active.arms=active.arms+1;active.session=session;active.armSerial=serial;self.phase=0;return true
            end
            function model:pending()return self.phase~=nil end
            function model:step(session,current,serial)
                assert(port.inEngineTick()and port.currentSession()==session)
                assert(port.sameOwner(session.ownerContext,current))
                assert(serial>active.armSerial and serial>(active.lastSerial or 0),'one phase per later EngineTick serial')
                active.lastSerial=serial;active.steps=active.steps+1;self.phase=self.phase+1
                if active.throwStep then error('injected diagnostic routing failure')end
                if self.phase==3 then self.phase=nil end
                return true
            end
            function model:cancel(reason)
                active.cancels[#active.cancels+1]=reason;self.phase=nil
                if reason=='fpv_exit'and active.throwStep then assert(not port.inEngineTick(),'thrown update must reset private tick gate before teardown')end
            end
            return model
        end}
    end
    return originalDofile(path)
end
local sequence=0
local function input()
    sequence=sequence+1;f.input(string.format('1 %d 100000 1 1 32767 32767 0 32767 0 0 0 %d',sequence,sequence))
end
local function tick()input();f.tick()end
local function start()
    f.cleanup();active={arms=0,steps=0,cancels={}};sequence=0;dofile=instrument
    local ok,why=pcall(f.reset);dofile=originalDofile;assert(ok,why)
    input();f.toggle();assert(active.arms==1 and active.steps==0);assert(not active.port.inEngineTick())
end
print=function()end
local ok,why=pcall(function()
    start();tick();tick();tick();assert(active.steps==3)
    for _=1,10 do tick()end;assert(active.steps==3 and active.arms==1 and not active.port.inEngineTick())
    originalPrint('PASS actual main diagnostic route: successful entry arms once; three later EngineTicks; completed job never steps again')
    start();active.session.radio.model={current=function()return false end,close=function()end}
    tick();assert(active.steps==0,'radio/journal retirement must precede diagnostic camera/native work')
    assert(active.cancels[#active.cancels]=='owner_context_retired'and not active.port.inEngineTick())
    originalPrint('PASS actual main diagnostic route: original experimental epoch barrier retires before any diagnostic phase')
    start();active.throwStep=true;tick();assert(active.steps==1 and not active.port.inEngineTick())
    assert(active.cancels[#active.cancels]=='fpv_exit')
    originalPrint('PASS actual main diagnostic route: thrown update clears private EngineTick scope before emergency teardown')
end)
f.cleanup();dofile=originalDofile;print=originalPrint;assert(ok,why)
print('PASS all 3 actual main opt-in diagnostic routing contracts; no native export or target execution')
