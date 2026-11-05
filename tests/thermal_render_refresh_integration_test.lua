-- Production Lua Backend/Port/Lease with an injected independent proxy state.
-- This is scheduling/ownership evidence, not game/GPU render confirmation.
local runtime='mod/Scripts/'
local Backend=dofile(runtime..'thermal_backend.lua')
local old=rawget(_G,'ZONEFPV_THERMAL_BACKEND_FIXTURE_ONLY')
_G.ZONEFPV_THERMAL_BACKEND_FIXTURE_ONLY=true
local Fixture=dofile('tools/thermal-material/prototype/thermal_backend_test.lua')
_G.ZONEFPV_THERMAL_BACKEND_FIXTURE_ONLY=old
local function check(v,m)assert(v,m or'check failed')end
local function eq(a,b,m)assert(a==b,(m or'different')..': '..tostring(a)..' ~= '..tostring(b))end
local function fixture(capability)
    local f=Fixture.fixture(true,true);local dispatch=f.dispatch
    f.ready.componentFieldsBatch=true;f.ready.componentRenderRefresh=capability==true
    f.proxy={};f.refreshCalls=0;f.refreshPulses=0
    f.dispatch=function(op,scope,...)
        local args=table.pack(...)
        if op~='componentFields'or args[3]~='refresh'then return dispatch(op,scope,table.unpack(args,1,args.n))end
        f.refreshCalls=f.refreshCalls+1
        if f.refreshCost then f.clock=f.clock+f.refreshCost end
        local before=f.stencilWrites or 0
        local result=dispatch(op,scope,args[1],args[2],'arm',args[4])
        if not result or not result.ok then return result end
        local proof=f.proofs[args[2]];local object=proof.identity.object
        local lease=f.tupleNative[args[2]];local depth=lease.bRenderCustomDepth;local tag=lease.CustomDepthStencilValue
        if(f.stencilWrites or 0)~=before then f.proxy[args[2]]=true
        elseif depth and depth.owned and depth.original==false and depth.written==true
            and tag and tag.owned and tag.written==args[4]then
            -- New native endpoint owns the two typed setters and complete
            -- graph/view/common closing proof; Lua never calls UE setters.
            object.bRenderCustomDepth=false;f.refreshPulses=f.refreshPulses+1
            if f.refreshHook then f.refreshHook(args[2],object)end
            if f.refreshAbort then return {ok=false,reason='correlated refresh partial result',owned=result.owned}end
            object.bRenderCustomDepth=true;f.proxy[args[2]]=true
        end
        return result
    end
    f.backend=Backend.new(f.dispatch,{cooperative=true,fieldOnly=true,clock=function()return f.clock end})
    function f.advance(count)
        for _=1,count do f.now=(f.now or 0)+(f.frameDelta or 1/60);f.step(f.now)end
    end
    function f.assigned(count)
        for _=1,300 do
            local s=f.backend:status()
            if s.assignedSlots==count and not s.logicalPhasePending then return end
            f.advance(1)
        end
        error('assignment did not complete')
    end
    return f
end
local passed=0
local focus=os.getenv('ZONEFPV_RENDER_REFRESH_FOCUS')
local function test(name,fn)if focus and not name:find(focus,1,true)then return end;fn();passed=passed+1;print('PASS '..name)end

test('correct CPU tuple with stale proxy receives a bounded settling refresh without a mode cycle',function()
    local f=fixture(true);f.active();local row=f.record(1,'near-NPC')
    check(f.backend:offerComponent(f.discovery(row),'clothing',100^2));f.assigned(1)
    eq(row.mesh.bRenderCustomDepth,true);eq(row.mesh.CustomDepthStencilValue,242)
    f.proxy[row.ownership.nativeToken]=false
    local completed
    for step=1,90 do
        f.advance(1)
        if f.proxy[row.ownership.nativeToken]then completed=step;break end
    end
    print('TRACE injected correct-CPU stale-proxy settling_updates='..tostring(completed)..' refresh_pulses='..f.refreshPulses)
    check(completed and completed<=30,'correct scalar fields alone cannot acknowledge independent proxy repair')
    check(f.refreshPulses==1,'one finite settling pulse expected')
    eq(f.backend:status().assignedSlots,1);eq(f.backend:status().state,'active')
    eq(f.count('generationBegin'),1,'refresh must not rebuild the generation')
end)

test('old native capability never receives render refresh requests',function()
    local f=fixture(false);f.active();local row=f.record(1,'old-native')
    check(f.backend:offerComponent(f.discovery(row),'clothing',1));f.assigned(1);f.advance(180)
    eq(f.refreshCalls,0);eq(f.refreshPulses,0);eq(f.backend:status().assignedSlots,1)
end)

test('borrowed custom depth remains healthy and is never pulsed or acquired',function()
    local f=fixture(true);f.active();local row=f.record(1,'borrowed-depth');row.mesh.bRenderCustomDepth=true
    check(f.backend:offerComponent(f.discovery(row),'clothing',1));f.assigned(1);f.advance(90)
    check(f.refreshCalls>0);eq(f.refreshPulses,0);eq(f.backend:status().assignedSlots,1)
    check(not f.tupleNative[row.ownership.nativeToken].bRenderCustomDepth,'refresh cannot acquire foreign preexisting depth')
    check(f.backend:stop('borrowed depth stop'));f.untilState('idle',60);eq(row.mesh.bRenderCustomDepth,true)
end)

test('periodic refresh is near only and has a per-component one-second floor',function()
    local f=fixture(true);f.active();local near,far=f.record(1,'near'),f.record(1,'far')
    check(f.backend:offerComponent(f.discovery(near),'clothing',100^2))
    check(f.backend:offerComponent(f.discovery(far),'clothing',6000^2));f.assigned(2);f.advance(90)
    local before=f.refreshPulses
    for _=1,20 do
        f.backend:auditComponent(f.discovery(near),'clothing',100^2)
        f.backend:auditComponent(f.discovery(far),'clothing',6000^2)
        f.advance(1)
    end
    check(f.refreshPulses-before<=1,'rapid ordinary audits cannot pulse every0.2seconds')
    f.proxy[near.ownership.nativeToken]=false;f.proxy[far.ownership.nativeToken]=false
    for _=1,180 do
        if not f.backend:status().logicalPhasePending then
            f.backend:auditComponent(f.discovery(near),'clothing',100^2)
            f.backend:auditComponent(f.discovery(far),'clothing',6000^2)
        end
        f.advance(1)
    end
    check(f.proxy[near.ownership.nativeToken]);eq(f.proxy[far.ownership.nativeToken],false,'far whole-area periodic pulses are excluded')
end)

test('a scalar reset while settling is queued is repaired without a redundant pulse',function()
    local f=fixture(true);f.active();local row=f.record(1,'reset-during-settling')
    check(f.backend:offerComponent(f.discovery(row),'clothing',1));f.assigned(1)
    row.mesh.bRenderCustomDepth=false;f.proxy[row.ownership.nativeToken]=false;f.advance(40)
    eq(row.mesh.bRenderCustomDepth,true);check(f.proxy[row.ownership.nativeToken]);eq(f.refreshPulses,0)
    eq(f.backend:status().assignedSlots,1)
end)

test('mixed native fallback retains all exact refresh jobs and continues the guarded individual route',function()
    local f=fixture(true);f.active();local rows={}
    for index=1,3 do
        rows[index]=f.record(1,'fallback-refresh-'..index)
        check(f.backend:offerComponent(f.discovery(rows[index]),'clothing',index))
    end
    f.batchFallback={[rows[2].ownership.nativeToken]=true};f.assigned(3);f.advance(90)
    eq(f.backend:status().assignedSlots,3)
    for _,row in ipairs(rows)do check(f.proxy[row.ownership.nativeToken],'fallback must not strand an exact pending peer')end
    check(f.backend:stop('fallback cleanup'));f.untilState('idle',90)
end)

test('partial refresh keeps owned cleanup intent and ordinary reverse restoration still closes it',function()
    local f=fixture(true);f.active();local row=f.record(1,'partial-refresh')
    check(f.backend:offerComponent(f.discovery(row),'clothing',1));f.assigned(1)
    f.refreshHook=function()f.refreshAbort=true;f.clock=f.clock+.005 end
    for _=1,30 do f.advance(1);if f.refreshPulses>0 then break end end
    eq(f.refreshPulses,1);eq(row.mesh.bRenderCustomDepth,false)
    local generation
    for index=1,32 do local name,value=debug.getupvalue(f.backend.status,index);if name=='g'then generation=value;break end end
    check(generation.records[1].lease.compoundIntent,'failed pulse retains original exact cleanup debt')
    check(f.backend:stop('partial refresh cleanup'));f.untilState('idle',90)
    eq(row.mesh.bRenderCustomDepth,false);eq(row.mesh.CustomDepthStencilValue,18);eq(row.mesh.CustomDepthStencilWriteMask,4)
end)

test('stop before a settling refresh cancels only its scheduling and preserves exact field cleanup',function()
    local f=fixture(true);f.active();local row=f.record(1,'stop-before-settle')
    check(f.backend:offerComponent(f.discovery(row),'clothing',1));f.assigned(1)
    check(f.backend:stop('queued settle cancellation'));f.untilState('idle',60)
    eq(f.refreshCalls,0);eq(row.mesh.bRenderCustomDepth,false);eq(row.mesh.CustomDepthStencilValue,18)
end)

test('a nearby twelve-part outfit settles before a distant crowd without increasing RPC or frame limits',function()
    local f=fixture(true);f.frameDelta=1/30;f.refreshCost=.005;f.active();local near,first,complete={}
    for index=1,72 do
        local row=f.record(1,'far-crowd-'..index)
        check(f.backend:offerComponent(f.discovery(row),'clothing',6000^2))
    end
    for index=1,12 do
        local row=f.record(1,'near-outfit');near[row.ownership.nativeToken]=row
        check(f.backend:offerComponent(f.discovery(row),'clothing',100^2))
    end
    local frame
    f.fieldAfter=function(token,name,value,restoring)
        if near[token]and name=='bRenderCustomDepth'and value and not restoring then
            first=first or frame;f.proxy[token]=false
        end
    end
    for step=1,240 do
        frame=step;f.advance(1)
        local ready=true
        for token in pairs(near)do ready=ready and f.proxy[token]==true end
        if ready then complete=step;break end
    end
    print('TRACE injected near12/far72 first_arm='..tostring(first)..' last_proxy='..tostring(complete)..' delta_frames='..tostring(first and complete and complete-first)..' modeled30Hz only')
    check(first and complete and complete-first<=24,'near outfit must not wait for all distant settling jobs')
    check(f.backend:status().assignedSlots>=12,'settling must retain existing fresh body admission')
    local batchTimes={}
    for _,event in ipairs(f.events)do
        if event.op=='componentFieldsBatch'and event.args[2]=='refresh'then
            check(#event.args[4]<=3,'refresh cohort remains below existing native prefix cap')
            batchTimes[#batchTimes+1]=event
        end
    end
    check(#batchTimes>=4)
end)

test('zero-prefix refresh deferral retains the job while fresh NPC field admission continues',function()
    local f=fixture(true);f.active();local old=f.record(1,'deferred-refresh')
    check(f.backend:offerComponent(f.discovery(old),'clothing',1));f.assigned(1)
    f.batchReply=function(result,action)
        if action=='refresh'then return {consumed=0,items={},deferred=true}end
        return result
    end
    f.advance(12)
    local fresh=f.record(1,'new-NPC-during-refresh-deferral')
    check(f.backend:offerComponent(f.discovery(fresh),'clothing',1));f.assigned(2)
    eq(fresh.mesh.bRenderCustomDepth,true);eq(f.backend:status().assignedSlots,2)
    f.batchReply=nil;f.advance(60)
    check(f.proxy[fresh.ownership.nativeToken]);check(f.proxy[old.ownership.nativeToken])
    check(f.backend:stop('deferred refresh stop'));f.untilState('idle',60)
end)

print('PASS '..passed..' render refresh integration contracts; injected proxy only')
