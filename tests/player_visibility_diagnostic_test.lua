-- Observe the real budgeted module over the existing modeled-binding fixture.
local path='tests/player_visibility_budget_test.lua'
local file=assert(io.open(path,'rb'));local text=file:read('a');file:close()
local prefix=assert(text:match('^(.-)\ntest%('))
local helpers=assert(load(prefix..'\nreturn {fixture=fixture,factory=factory}','@'..path))()
local n=0
local function test(name,fn)fn();n=n+1;print('PASS '..name)end
local function observed(fn)
    local raw=print;local messages={}
    print=function(line)
        if type(line)=='string'and line:find('[ZoneFPV] Equipment visibility slow ',1,true)then messages[#messages+1]=line end
    end
    local ok,err=pcall(fn,messages);print=raw;assert(ok,err)
end
local function once(f,object,method,seconds,action)
    f.hook=function(o,name)
        if o==object and name==method then
            f.hook=nil;f.clock=f.clock+seconds
            if action then action()end
        end
    end
end

test('threshold and one-second session rate limit retain only fixed phase labels',function()
    local f=helpers.fixture()
    observed(function(lines)
        once(f,f.mesh,'GetFName',.020);f.pump(.1)
        assert(#lines==0,'sub25ms phases must not emit an overshoot diagnostic')
        once(f,f.mesh,'GetFName',.025);f.pump(.11)
        assert(#lines==1 and lines[1]:find('phase=direct references ',1,true),
            'slow direct reference phase must be observable')
        assert(lines[1]:find('elapsed_ms=',1,true)and lines[1]:find('budget_ms=4.000',1,true))
        for index=1,4 do once(f,f.mesh,'GetFName',.025);f.pump(.11+index/100)end
        assert(#lines==1,'repeated expensive pumps inside one second must be rate limited')
        f.clock=f.clock+1;once(f,f.mesh,'GetFName',.025);f.pump(.2)
        assert(#lines==2,'the next second may publish one fresh phase observation')
        for _,line in ipairs(lines)do assert(not line:find('Mesh_',1,true)and not line:find('Actor_',1,true))end
    end)
    f.guard.restore(f.s)
end)

test('native inventory and queued capture overshoots identify separate phases',function()
    for _,capture in ipairs({false,true})do
        local f=helpers.fixture();f.s.playerVisibility.nextScan=0
        if capture then
            local c=f.track(helpers.factory.component(80,f.pawn,true,true))
            f.pawn.components[#f.pawn.components+1]=c;once(f,c,'GetFName',.035)
        else once(f,f.pawn,'K2_GetComponentsByClass',.040)end
        observed(function(lines)
            for _=1,1000 do f.pump(3);if #lines>0 then break end end
            local phase=capture and'component capture'or'component inventory'
            assert(#lines==1 and lines[1]:find('phase='..phase..' ',1,true),'missing '..phase..' diagnostic')
        end)
        f.guard.restore(f.s)
    end
end)

test('initial atomic capture has its own phase and a new session resets the rate limit',function()
    local f=helpers.fixture();f.guard.restore(f.s)
    observed(function(lines)
        once(f,f.pawn,'K2_GetComponentsByClass',.030)
        f.guard.update(f.s,3,4)
        assert(#lines==1 and lines[1]:find('phase=initial capture ',1,true))
        f.guard.restore(f.s)
        once(f,f.pawn,'K2_GetComponentsByClass',.030)
        f.guard.update(f.s,3.1,4)
        assert(#lines==2,'a new presentation journal must not inherit the old session log deadline')
    end)
    f.guard.restore(f.s)
end)

test('a getter that exits the session cannot publish diagnostics from its retired queue',function()
    local f=helpers.fixture();f.pump(.1)
    observed(function(lines)
        once(f,f.pawn.components[24],'GetFName',.040,function()f.guard.restore(f.s)end)
        for _=1,1000 do f.pump(.2);if not f.s.playerVisibility then break end end
        assert(not f.s.playerVisibility and #lines==0,'retired work must neither continue nor publish a current-session diagnostic')
    end)
end)
print('PASS '..n..' presentation phase diagnostic groups; modeled clock only, no render/FPS claim')
