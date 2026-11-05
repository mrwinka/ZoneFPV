-- Execute actual main through the same lifecycle fixture used by
-- rc3_main_integration_test. Only the player-double/native-weapon adapters
-- are replaced; capture argument 5 at start and argument 3 at update.
ZONEFPV_LIFECYCLE_FIXTURE_ONLY=true
local f=dofile('tests/lifecycle_test.lua')
ZONEFPV_LIFECYCLE_FIXTURE_ONLY=nil
local originalDofile,originalPrint=dofile,print
local active
local fakeDouble={
    start=function(...)
        assert(select('#',...)==5,'actual main must pass the body collision policy as start argument five')
        local s,gameplay,now,log,collision=...
        assert(s and s.pawn and s.world and type(now)=='number'and type(log)=='function')
        assert(type(collision)=='boolean','body start collision policy must be explicit boolean')
        active.session=s;active.startPolicy=collision;active.starts=active.starts+1
        return true
    end,
    update=function(...)
        assert(select('#',...)==3,'actual main must pass the body collision policy as update argument three')
        local s,now,collision=...
        assert(s==active.session and type(now)=='number'and type(collision)=='boolean')
        active.updates=active.updates+1;active.updatePolicy=collision
        assert(collision==active.expected,'every active callback must retain the raw body collision policy')
    end,
    restore=function(s)assert(s==active.session);active.restores=active.restores+1 end,
    abandon=function()end,
}
local function instrument(path)
    if path:match('[/\\]player_double%.lua$')then return fakeDouble end
    local m=originalDofile(path)
    if path:match('[/\\]config%.lua$')then active.cfg=m end
    return m
end
local function fresh()
    active.sequence=active.sequence+1
    f.input(string.format('1 %d 100000 1 1 32767 32767 0 32767 0 0 0 %d',active.sequence,active.sequence))
end
print=function()end -- Expected missing-native fixture messages are not test evidence.
local ok,why=xpcall(function()
    local groups=0
    for _,mode in ipairs({0,1,3})do
        for _,collision in ipairs({false,true})do
            for _,noclip in ipairs({false,true})do
                f.cleanup()
                active={starts=0,updates=0,restores=0,sequence=0,expected=collision and not noclip}
                local weapons={}
                dofile=instrument
                f.reset({collision=collision,noclip=noclip,weaponsFixture=weapons,
                    armament=string.format('1 %d 1 0 3',mode)})
                dofile=originalDofile
                fresh();f.toggle();fresh();f.tick();fresh();f.tick()
                local s=assert(active.session,'main never entered body preparation')
                assert(f.state().pc.view==f.state().camera and active.starts==1 and active.updates>=2,
                    'body policy must be exercised through actual FPV entry and active EngineTick updates')
                assert(active.cfg.collision==collision and active.startPolicy==active.expected and active.updatePolicy==active.expected)
                assert(s.weaponMode==mode and weapons.session==s)
                assert(s.noclip==(noclip and mode==0),'kamikaze and combined modes must retain forced drone collision')
                if noclip and mode~=0 then
                    assert(s.noclip==false and active.startPolicy==false and active.updatePolicy==false,
                        'raw noclip keeps body pass-through even while kamikaze forces effective session.noclip false')
                end
                fresh();f.toggle();f.restored()
                assert(active.restores==1,'actual-main exit must restore the captured body owner exactly once')
                groups=groups+1
                originalPrint(string.format('PASS actual main body policy: mode=%d cfg.collision=%s raw.noclip=%s effective.noclip=%s body.collision=%s',
                    mode,tostring(collision),tostring(noclip),tostring(s.noclip),tostring(active.expected)))
            end
        end
    end
    assert(groups==12)
    originalPrint('PASS 12 actual-main body collision policy cases; native/player_double adapters modeled, no live pixels')
end,debug.traceback)
dofile,print=originalDofile,originalPrint;f.cleanup()
assert(ok,why)
