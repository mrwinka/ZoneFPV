-- Actual main and actual visibility module over the established lifecycle UE
-- adapter. Artificial clock cost forces a pass across multiple EngineTicks.
ZONEFPV_LIFECYCLE_FIXTURE_ONLY=true
local f=dofile('tests/lifecycle_test.lua')
ZONEFPV_LIFECYCLE_FIXTURE_ONLY=nil
local rawDofile,rawOpen=dofile,io.open
local source=arg[1]or'mod/Scripts/main.lua'
local stats={calls=0,sequence=0,budgetArgs={},clock=0}
local visibility,session
dofile=function(path)
    if path=='mod/Scripts/main.lua'and source~=path then
        local file=assert(rawOpen(source,'rb'));local text=file:read('a');file:close()
        return assert(load(text,'@mod/Scripts/main.lua'))()
    end
    local module=rawDofile(path)
    if path:match('[/\\]player_visibility%.lua$')then
        visibility=module;local update=module.update
        module.clock=function()stats.clock=stats.clock+.003;return stats.clock end
        module.update=function(s,now,budget)
            session=s;stats.calls=stats.calls+1;stats.budgetArgs[#stats.budgetArgs+1]=budget
            -- Also supply the supported4ms request to the baseline adapter:
            -- the counterexample concerns main starving pending work.
            return update(s,now,budget or 4)
        end
    end
    return module
end
local ok,err=pcall(function()
    f.reset();dofile=rawDofile
    local state=f.state()
    function state.pawn:GetWorld()return state.world end
    local function tick()
        stats.sequence=stats.sequence+1
        f.input(string.format('1 %d 100000 1 1 32767 32767 0 32767 0 0 0 %d',stats.sequence,stats.sequence))
        f.tick()
    end
    f.toggle();assert(f.state().pc.view==f.state().camera)
    local pendingTicks,completed=0,false
    for _=1,200 do
        local before=stats.calls;local pending=session and visibility.pending(session)
        tick()
        if pending then
            pendingTicks=pendingTicks+1
            assert(stats.calls==before+1,'main must pump pending equipment work on the next EngineTick instead of waiting100ms')
            if not visibility.pending(session)then completed=true;break end
        end
    end
    assert(pendingTicks>=3 and completed,'exercise a real multi-callback visibility pass')
    assert(f.state().camera.transforms>pendingTicks,'camera and input updates continue while cosmetic work is pending')
    for _,budget in ipairs(stats.budgetArgs)do assert(budget==4,'main must request the bounded presentation path')end
    tick();f.toggle();f.restored()
    assert(not visibility.pending(session),'ordinary exit must cancel all pending presentation work')
end)
dofile=rawDofile;f.cleanup();assert(ok,err)
print('PASS actual main pumps bounded pending visibility every EngineTick while camera/input and exit remain live')
