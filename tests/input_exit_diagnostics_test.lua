-- Exercise the real loaded main.lua packet closure and exit route. No game I/O.
local source=arg[1]or 'mod/Scripts/main.lua'
local rawDofile,rawPrint,rawOpen=dofile,print,io.open
ZONEFPV_LIFECYCLE_FIXTURE_ONLY=true
local fixture=rawDofile('tests/lifecycle_test.lua')
ZONEFPV_LIFECYCLE_FIXTURE_ONLY=nil
local messages={}
print=function(message)messages[#messages+1]=tostring(message)end
local function named(root,wanted,seen)
    if type(root)~='function'then return end
    seen=seen or {};if seen[root]then return end;seen[root]=true
    local children={}
    for index=1,100 do
        local name,value=debug.getupvalue(root,index)
        if not name then break end
        if name==wanted then return value,index,root end
        if type(value)=='function'then children[#children+1]=value end
    end
    for _,child in ipairs(children)do
        local value,index,owner=named(child,wanted,seen)
        if value~=nil then return value,index,owner end
    end
end
local function set(fn,name,value)
    local _,index,owner=named(fn,name)
    assert(index,'missing real main upvalue '..name)
    assert(debug.setupvalue(owner,index,value)==name)
end
local packet,current,reads
local function sample(sequence,connected,epoch,device)
    return {seq=sequence or 1,time=epoch or 100000,connected=connected~=false,
        focused=true,axes={32767,32767,0,32767,0,0,0,0},buttons=0,device=device}
end
local function reset(active)
    fixture.cleanup();messages={}
    dofile=function(path)
        if path=='mod/Scripts/main.lua'then
            local file=assert(rawOpen(source,'rb'));local code=file:read('*a');file:close()
            return assert(load(code,'@mod/Scripts/main.lua'))()
        end
        return rawDofile(path)
    end
    fixture.reset();dofile=rawDofile
    packet=assert(named(fixture.tick,'packet'),'actual main packet closure unavailable')
    current=sample();reads=0
    set(packet,'readFrameInput',function()reads=reads+1;return current end)
    if active then fixture.toggle();assert(fixture.state().spawned==1)end
end
local function rejected(expected,actions)
    local value,reason,observed=packet(actions)
    assert(value==nil,'expected rejection '..expected)
    assert(reason==expected,'expected '..expected..', got '..tostring(reason))
    assert(observed==current or current==nil,'diagnostics must carry the rejected snapshot')
end
local ok,why=pcall(function()
    reset();current=nil;rejected('missing_sample')
    reset();current=sample(1,true,100000,100);rejected('device_changed')
    assert(named(packet,'calibrationDevice')==100,'device selection side effect retained')
    reset();set(packet,'calibrationDevice',200);current=sample(1,true,100000,200)
    rejected('missing_calibration')
    reset();current=sample(1,false);rejected('controller_disconnected')
    reset();current=sample(1,true,97999);rejected('epoch_stale')
    reset();current=sample(1,true,102001);rejected('epoch_stale')
    reset();current=sample(1,true,98000);assert(packet(),'2-second old epoch remains valid at boundary')
    current=sample(2,true,102000);assert(packet(),'2-second future epoch remains valid at boundary')
    reset();assert(packet());current=nil
    fixture.advance(.25);assert(packet(),'last sample retains exactly250ms lease')
    fixture.advance(.001);rejected('sequence_stall_idle')
    reset(true);set(packet,'clock',function()return 10.5 end);rejected('sequence_stall_no_heartbeat')
    reset(true);assert(packet());set(packet,'clock',function()return 10.5 end)
    local paused=assert(packet({ready=true}))
    assert(paused.staleInput and paused.paused and not paused.focused,'stale controls must freeze')
    local guard=rawDofile('mod/Scripts/focus_guard.lua');local state={}
    assert(guard.delta(state,paused,.5)==0,'stale sticks never integrate')
    set(packet,'clock',function()return 11.249 end)
    assert(packet({ready=true}),'749ms bounded wait remains frozen')
    set(packet,'clock',function()return 11.25 end)
    rejected('sequence_stall_wait_unavailable',{ready=true})
    current=sample(2);local fresh=assert(packet({ready=true}))
    assert(guard.delta(state,fresh,.75)==0,'resumed frame discards paused interval')
    assert(guard.delta(state,fresh,.01)==.01,'next fresh frame advances normally')
    reset(true);current=sample(2,false);local before=reads
    fixture.tick();assert(reads==before+1,'diagnostic must reuse the existing packet read; got '..(reads-before))
    local diagnostics=0
    for _,message in ipairs(messages)do
        if message:find('Input rejected: ',1,true)then
            diagnostics=diagnostics+1
            assert(message:find('reason=controller_disconnected',1,true))
            assert(message:find('seq=2',1,true)and message:find('connected=false',1,true))
            assert(#message<512,'exit diagnostics are a single bounded line')
        end
    end
    assert(diagnostics==1,'exactly one input rejection diagnostic per exit')
    fixture.restored();assert(fixture.state().destroyed==1,'original generic exit restores character')
    for _,message in ipairs(messages)do
        if message:find('Character mode: controller disconnected or stale input',1,true)then return end
    end
    error('public generic exit reason changed')
end)
fixture.cleanup();dofile,print=rawDofile,rawPrint
assert(ok,why)
print('PASS actual main packet rejection reasons; unchanged250ms/750ms/2s limits, frozen sticks, clean resume and one bounded generic-exit diagnostic')
