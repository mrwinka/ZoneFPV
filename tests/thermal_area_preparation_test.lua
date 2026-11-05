-- Actual Vision/Backend/Port/Lease scheduling with injected native identity,
-- fields and time. No live game, renderer publication or streaming claim.
local function check(v,m)assert(v,m or'check failed')end
local function eq(a,b,m)assert(a==b,(m or'different')..': '..tostring(a)..' ~= '..tostring(b))end
local function prefix(path,tail)
    local h=assert(io.open(path,'rb'));local s=h:read('*a');h:close()
    return assert(load(assert(s:match('^(.-)local passed=0'))..tail,'@'..path))()
end
local V=prefix('tests/thermal_vision_integration_test.lua','return {fixture=fixture,fieldComponent=fieldComponent,offered=offered,untouched=untouched,f=f,vision=vision}')
local R=prefix('tests/thermal_render_refresh_integration_test.lua','return {fixture=fixture}')
ZONEFPV_THERMAL_BACKEND_FIXTURE_ONLY=true
local B=dofile('tools/thermal-material/prototype/thermal_backend_test.lua');ZONEFPV_THERMAL_BACKEND_FIXTURE_ONLY=nil
local function areaFixture(npcCount,partsEach)
    local a=V.fixture();local n=B.fixture(true,true);n.ready.componentFieldsBatch=true;n.ready.componentCaptureBatch=true;n.ready.componentRenderRefresh=true
    local oldIdentity,oldMatches=n.identity,n.matches
    n.identity=function(o)
        if type(o.GetAddress)=='function'then return {address=o:GetAddress(),class=o:GetClass():GetAddress(),serial=o:GetAddress()+1000,name=o:GetFName(),object=o}end
        return oldIdentity(o)
    end
    n.matches=function(id,o)
        if o and type(o.GetAddress)=='function'then
            if not o:IsValid()then return false end;local p=n.identity(o)
            return id and id.address==p.address and id.class==p.class and id.serial==p.serial and id.name==p.name
        end
        return oldMatches(id,o)
    end
    n.scope.session=a.session;a.options.scope=function(s)if s==a.session and a.view then return n.scope end end
    a.options.driver.dispatch=function(_,...)return n.dispatch(...)end
    a.options.backend=function(dispatch)
        n.backend=dofile('mod/Scripts/thermal_backend.lua').new(dispatch,{cooperative=true,fieldOnly=true,nativeCandidateQueue=true,clock=function()return n.clock end})
        return n.backend
    end
    local roots,rows={},{}
    function a.addNPC(index,count,base,agentType)
        local x=(base or 0)+(index%2==0 and -1 or 1)*(300+index*20)
        local body=V.fieldComponent(a,{x=x,type=agentType,name='AreaNPC'..index..':CharacterMesh0',assetName='/Game/SK_ful_area.SK_ful_area'})
        body.entry.key=body.entry.actor:GetAddress();body.entry.name=body.entry.actor:GetFName()
        body.entry.actor.RootComponent=body.mesh;local components={body.mesh};local root={body=body,rows={body},components=components};roots[#roots+1]=root
        local function add(row)
            local mesh=row.mesh;mesh.bRenderCustomDepth=false;mesh.CustomDepthStencilValue=18;mesh.CustomDepthStencilWriteMask=4
            local h='component-'..mesh:GetAddress();n.proofs[h]={identity=n.identity(mesh),owner=n.identity(body.entry.actor),root='area-root-'..index,rootToken='area-root-'..index,world='world-1',path={},nativeToken=h}
            rows[#rows+1]=row
        end
        add(body)
        for part=2,count do
            local row=V.fieldComponent(a,{x=x,type=3,actor=body.entry.actor,name='AreaNPC'..index..':Cloth'..part,assetName='/Game/SK_clo_area.SK_clo_area'})
            -- Production cache holds one Agent row, not a row per mesh.
            table.remove(a.session.worldExperiments.entries);row.entry=body.entry
            row.mesh.parent=body.mesh;components[#components+1]=row.mesh;root.rows[#root.rows+1]=row;add(row)
        end
        function body.entry.actor:K2_GetComponentsByClass()return components end
        return root
    end
    for index=1,npcCount do a.addNPC(index,partsEach)end
    n.hook=function()n.clock=n.clock+.009 end
    V.vision.clock=function()return n.clock end
    local maxActiveCalls=0
    function a.tick()
        a.frames=(a.frames or 0)+1;local before=#n.events;local active=n.backend and n.backend:status().active
        V.vision.update(a.session,a.frames/30)
        local calls=#n.events-before
        check(calls<=2,'native aggregate call cap cannot increase')
        if active then maxActiveCalls=math.max(maxActiveCalls,calls);check(calls<=1,'a9ms first active RPC must defer the second beyond soft4ms')end
    end
    function a.begin()a.view=true;check(V.vision.apply(a.session,3,V.f.log))end
    function a.allArmed(first,last)
        for index=first or 1,last or #rows do if not rows[index].mesh.bRenderCustomDepth then return false end end
        return true
    end
    function a.maxActiveCalls()return maxActiveCalls end
    return a,n,roots,rows
end
if rawget(_G,'ZONEFPV_THERMAL_AREA_FIXTURE_ONLY')then return {V=V,R=R,B=B,areaFixture=areaFixture}end
local passed=0;local focus=os.getenv('ZONEFPV_THERMAL_AREA_FOCUS')
local function test(name,fn)if focus and not name:find(focus,1,true)then return end;fn();passed=passed+1;print('PASS '..name)end
local function advance(f,count)
    for _=1,count do f.now=(f.now or 0)+1/30;f.step(f.now)end
end
local function assigned(f,count)
    for _=1,1200 do if f.backend:status().assignedSlots==count and not f.backend:status().logicalPhasePending then return end;advance(f,1)end
    error('assignment did not complete')
end
local function generation(f)
    for index=1,40 do local name,value=debug.getupvalue(f.backend.status,index);if name=='g'then return value end end
end
local function cleanupFixture(count)
    local f=B.fixture(true,true);f.ready.componentFieldsBatch=true;f.active();local rows={}
    for index=1,count do rows[index]=f.record(1,'cleanup-root-'..index);check(f.backend:offerComponent(f.discovery(rows[index]),'clothing',1))end
    assigned(f,count);check(f.backend:setAreaPreparing(true));return f,rows
end
local function releaseCount(f)
    local batches,singles,retire=0,0,0
    for _,e in ipairs(f.events)do
        if e.op=='componentFieldsBatch'and e.args[2]=='release'then batches=batches+1
        elseif e.op=='componentFields'and e.args[3]=='release'then singles=singles+1
        elseif e.op=='componentRetire'then retire=retire+1 end
    end
    return batches,singles,retire
end

test('native advisory fullbody selection accepts empty path without aborting the whole NPC scan',function()
    local a=V.fixture();local status=a.model.status
    a.model.status=function(self)local value=status(self);value.nativeCandidateQueue=true;return value end
    local patch=V.fieldComponent(a,{x=100,name='NPC:CharacterMesh0',assetName='/Game/SK_chevron.SK_chevron'})
    patch.entry.actor.RootComponent=patch.mesh
    local body=V.fieldComponent(a,{x=100,type=3,actor=patch.entry.actor,name='NPC:FullBody',assetName='/Game/SK_ful_body.SK_ful_body'})
    body.mesh.parent=patch.mesh
    function patch.entry.actor:K2_GetComponentsByClass()return {patch.mesh,body.mesh}end
    a.start(3);a.run(120)
    check(not a.session.vision.logged['native-discovery'],'the observed line1396 exception must not finish the scan')
    check(V.offered(a,body.mesh),'complete body must be discovered after a patch-only primary')
    V.untouched(patch);V.untouched(body)
end)

test('area preparation keeps initial settling but defers repeat periodic refresh without losing jobs',function()
    local f=R.fixture(true);f.active();if f.backend.setAreaPreparing then check(f.backend:setAreaPreparing(true))end
    local row=f.record(1,'near-root');check(f.backend:offerComponent(f.discovery(row),'clothing',1));f.assigned(1);f.advance(90)
    check(f.refreshPulses==1,'initial settling is preserved during area preparation')
    local settled=f.refreshCalls;local oldPulses=0
    f.refreshHook=function(handle)if handle==row.ownership.nativeToken then oldPulses=oldPulses+1 end end
    for step=1,90 do
        if step%25==1 then local fresh=f.record(1,'incoming-'..step);check(f.backend:offerComponent(f.discovery(fresh),'clothing',4))end
        f.backend:auditComponent(f.discovery(row),'clothing',1);f.advance(1)
    end
    eq(oldPulses,0,'periodic old parts defer while new regional admission progresses')
    for _=1,150 do f.backend:auditComponent(f.discovery(row),'clothing',1);f.advance(1)end
    check(oldPulses>0 and f.backend:status().areaPeriodicEscapes>0,'a stalled preparation has a finite periodic escape')
    check(f.backend:status().areaPeriodicEscapes<=3,'escape is at most one cohort per second')
    if f.backend.setAreaPreparing then check(f.backend:setAreaPreparing(false))end
    for _=1,90 do f.backend:auditComponent(f.discovery(row),'clothing',1);f.advance(1);if f.refreshCalls>settled then break end end
    check(f.refreshCalls>settled,'normal periodic refresh resumes after preparation')
end)

test('regional Pending discovery queues several NPCs before Ready without captures setters or gaze queries',function()
    local a,n=areaFixture(3,20)
    n.beginReply={contract='ZoneFPV.ThermalWriter/1',status='Pending',step=0,prepareOnly=true};n.prepareReply=n.beginReply
    a.begin();for _=1,90 do a.tick()end
    eq(n.count('componentCapture'),0);eq(n.count('componentCaptureBatch'),0);eq(n.count('componentFields'),0);eq(n.count('componentFieldsBatch'),0)
    eq(n.stencilWrites,nil);eq(n.backend:status().records,60,'all three cached roots, rather than only one NPC, can queue advisory pieces')
    check(not n.backend:status().nativeComponentCapture and not n.backend:status().active)
end)

test('all cached nearby NPCs are prepared independent of gaze before completed roots restart their scan',function()
    local a,n,roots,rows=areaFixture(10,20);a.session.cameraForward={X=1,Y=0,Z=0}
    a.begin();local armedAt,settledAt
    for frame=1,2400 do
        a.tick()
        if not armedAt and a.allArmed()then armedAt=frame end
        local status=n.backend and n.backend:status();local area=a.session.vision.nativeArea
        if armedAt and area and area.censusReady and not a.session.vision.nativeAreaPreparing and status.pendingSettlingRefreshes==0 then settledAt=frame;break end
    end
    check(armedAt and settledAt,'finite region preparation must finish without camera rotation or direct gaze')
    local area=a.session.vision.nativeArea
    eq(area.roots,10);eq(area.notDiscovered,0);eq(area.discovering,0);eq(area.discovered,10)
    check(area.periodicScansDeferred>0,'completed NPCs must not restart while the region still discovers other roots')
    for _,row in ipairs(rows)do V.untouched(row)end
    print('TRACE actualArea roots=10 parts=200 rpcMs=9 hz=30 armedFrame='..armedAt..' settledFrame='..settledAt..' maxActiveRPC='..a.maxActiveCalls()..' captures='..n.backend:status().captureCalls)
end)

test('active streaming cleanup uses bounded exact release prefixes and native retired acknowledgements',function()
    local f,rows=cleanupFixture(9)
    for _,row in ipairs(rows)do check(f.backend:retireComponent(f.discovery(row),'area departed'))end
    for _=1,100 do advance(f,1);if f.backend:status().pendingComponentCleanup==0 then break end end
    local batches,singles,retire=releaseCount(f);eq(batches,3);eq(singles,0);eq(retire,0)
    eq(f.backend:status().componentCleanupDebt,0)
    for _,row in ipairs(rows)do eq(row.mesh.bRenderCustomDepth,false);eq(row.mesh.CustomDepthStencilValue,18);eq(row.mesh.CustomDepthStencilWriteMask,4);check(f.nativeRetired[row.ownership.nativeToken])end
end)

test('active cleanup zero prefix partial prefix and deep fallback keep exact leases until each closes',function()
    for _,kind in ipairs({'zero','partial','fallback'})do
        local f,rows=cleanupFixture(3)
        for _,row in ipairs(rows)do check(f.backend:retireComponent(f.discovery(row),'prefix case'))end
        if kind=='zero'then
            f.batchDeferred=true;advance(f,12);eq(f.backend:status().pendingComponentCleanup,3)
            for _,entry in ipairs(generation(f).records)do check(entry.lease.compoundIntent and not entry.closed)end
            f.batchDeferred=nil
        elseif kind=='partial'then f.batchPrefix=1
        else f.batchFallback={[rows[1].ownership.nativeToken]=true}end
        for _=1,200 do advance(f,1);if f.backend:status().pendingComponentCleanup==0 then break end end
        eq(f.backend:status().pendingComponentCleanup,0);eq(f.backend:status().componentCleanupDebt,0)
        for _,row in ipairs(rows)do check(f.nativeRetired[row.ownership.nativeToken]);eq(row.mesh.bRenderCustomDepth,false)end
        local _,singles=releaseCount(f);eq(singles,kind=='fallback'and 1 or 0)
    end
end)

test('malformed active cleanup prefix cannot acknowledge closure or reopen an old address',function()
    local f,rows=cleanupFixture(3)
    f.batchReply=function(result,action)if action=='release'then result.items[1],result.items[2]=result.items[2],result.items[1]end;return result end
    for _,row in ipairs(rows)do check(f.backend:retireComponent(f.discovery(row),'malformed release'))end
    advance(f,40);eq(f.backend:status().componentCleanupDebt,3)
    for _,entry in ipairs(generation(f).records)do check(entry.lease.compoundIntent and not entry.closed and entry.componentDebt)end
    local fresh=f.record(1,'recycled');fresh.mesh.address=rows[1].mesh.address;fresh.ownership.identity=f.identity(fresh.mesh)
    local captures=f.count('componentCapture');check(not f.backend:offerComponent(f.discovery(fresh),'clothing',1));eq(f.count('componentCapture'),captures)
end)

test('stop during an entered active release batch retains returned exact closures and completes ordinary stop',function()
    local f,rows=cleanupFixture(6);for _,row in ipairs(rows)do check(f.backend:retireComponent(f.discovery(row),'stop callback'))end
    local stopped=false
    f.hook=function(op,_,action)
        if op=='componentFieldsBatch'and action=='release'and not stopped then stopped=true;check(f.backend:stop('inside batch'))end
    end
    for _=1,160 do advance(f,1);if f.backend:status().state=='idle'then break end end
    check(stopped);eq(f.backend:status().state,'idle')
    for _,row in ipairs(rows)do eq(row.mesh.bRenderCustomDepth,false);check(f.nativeRetired[row.ownership.nativeToken])end
end)

test('regional camera cadence is bounded quarter-second and drift or cancellation still stops fresh work',function()
    local f=B.fixture(true,true);f.ready.componentFieldsBatch=true;f.active();check(f.backend:setAreaPreparing(true))
    local times={};f.hook=function(op,_,action)if op=='camera'and action=='verify'then times[#times+1]=f.now end end
    advance(f,60);check(#times>=7 and #times<=9)
    for index=2,#times do check(times[index]-times[index-1]<=.25+1/30+1e-9)end
    check(f.backend:setAreaPreparing(false));local before=#times;advance(f,30);check(#times-before>=7,'normal0.1s cadence remains subject to30Hz frame quantization')
    check(f.backend:setAreaPreparing(true));f.cameraDrift=true;advance(f,12);check(not f.backend:status().active)
    local b=B.fixture(true,true);b.ready.componentFieldsBatch=true;b.active();check(b.backend:setAreaPreparing(true));local stopCalls
    b.hook=function(op,_,action)if op=='camera'and action=='verify'and not stopCalls then stopCalls=#b.events;check(b.backend:stop('camera callback'))end end
    advance(b,1);check(stopCalls);check(not b.backend:status().active)
    for index=stopCalls+1,#b.events do check(b.events[index].op~='componentCapture'and b.events[index].op~='componentCaptureBatch')end
end)

test('uncapturable regional root has finite repeat-discovery escape and hidden rows do not consume eligibility',function()
    local a,n,roots=areaFixture(2,3);a.begin()
    for _=1,180 do a.tick();if a.allArmed()and not a.session.vision.nativeAreaPreparing then break end end
    local blocked=V.fieldComponent(a,{x=100,name='Uncapturable:CharacterMesh0',assetName='/Game/SK_ful_blocked.SK_ful_blocked'})
    blocked.entry.key=blocked.entry.actor:GetAddress();blocked.entry.actor.RootComponent=blocked.mesh
    function blocked.entry.actor:GetWorld()return V.f.object()end
    local hidden=V.fieldComponent(a,{x=100,name='Hidden:CharacterMesh0',assetName='/Game/SK_ful_hidden.SK_ful_hidden'})
    hidden.entry.key=hidden.entry.actor:GetAddress();hidden.entry.hiddenNPC=true;hidden.entry.actor.bHidden=true
    for _=1,120 do a.tick()end
    local area=a.session.vision.nativeArea;check(a.session.vision.nativeAreaPreparing and area.notDiscovered>0)
    check(area.periodicScanEscapes>0,'failed cache root cannot permanently suppress known roots late attachment scans')
    eq(area.hidden,1);eq(area.eligible,3)
    V.untouched(hidden);V.untouched(blocked)
end)

test('NPC and mutant foreground census stays100m while reserved loaded background may prepare without gaze',function()
    local a,n,roots,rows=areaFixture(2,4)
    local mutant=a.addNPC(3,4,0,2);mutant.body.entry.position.X=-700
    local far=a.addNPC(4,4,12000,2)
    a.session.scanner={markers={}};a.session.cameraForward={X=1,Y=0,Z=0}
    local function forbidden()error('regional thermal preparation cannot use projection or gaze')end
    a.session.controller={ProjectWorldLocationToScreen=forbidden}
    for _,root in ipairs(roots)do root.body.entry.actor.WasRecentlyRendered=forbidden;root.body.mesh.WasRecentlyRendered=forbidden end
    a.begin()
    for frame=1,400 do
        if frame%17==0 then a.session.cameraForward.X=-a.session.cameraForward.X end
        a.tick();if a.allArmed(1,12)and not a.session.vision.nativeAreaPreparing then break end
    end
    check(a.allArmed(1,12));eq(a.session.vision.nativeArea.eligible,3)
    check(n.backend:status().records>=12 and n.backend:status().records<=16,'foreground census excludes optional background records')
    eq(a.session.vision.nativeArea.eligible,3,'the optional background mutant never widens the foreground census')
    for index=13,16 do V.untouched(rows[index])end
    for _,row in ipairs(rows)do V.untouched(row)end
    check(roots[2].body.entry.position.X<0 and mutant.body.entry.type==2)
end)

test('mixed settling and periodic refresh cohort consumes the stalled-region escape exactly once',function()
    local f=R.fixture(true);f.active();check(f.backend:setAreaPreparing(true));local rows={}
    for index=1,2 do rows[index]=f.record(1,'mixed-'..index);check(f.backend:offerComponent(f.discovery(rows[index]),'clothing',index))end
    f.assigned(2);local g=generation(f)
    g.areaProgressAt=(f.now or 0)-2;g.areaPeriodicAt=0;g.nextRenderBatch=0;g.admissionsSinceRefresh=4
    for index,entry in ipairs(g.records)do entry.renderRefreshDue=0;entry.renderRefreshSettling=index==1 end
    for _=1,12 do f.advance(1);if f.refreshCalls>=2 then break end end
    eq(f.refreshCalls,2);eq(f.backend:status().areaPeriodicEscapes,1,'periodic member counts even when nearest first is settling')
end)

test('record capacity pressure clears after exact closure and cleanup remains fair to the new region',function()
    local f=B.fixture(true,true);f.ready.componentFieldsBatch=true;f.active();local old,new={},{}
    for index=1,500 do old[index]=f.record(1,'large-old-root');check(f.backend:offerComponent(f.discovery(old[index]),'clothing',100))end
    assigned(f,500)
    for index=1,12 do new[index]=f.record(1,'fresh-cap-root');check(f.backend:offerComponent(f.discovery(new[index]),'clothing',1))end
    check(f.backend:setAreaPreparing(true));for _,row in ipairs(old)do check(f.backend:retireComponent(f.discovery(row),'departed capacity'))end
    local pendingAtFirst,firstReleaseAt
    for frame=1,900 do
        advance(f,1)
        if not firstReleaseAt and select(1,releaseCount(f))>0 then firstReleaseAt=frame end
        if not pendingAtFirst and new[1].mesh.bRenderCustomDepth then pendingAtFirst=f.backend:status().pendingComponentCleanup end
        if new[12].mesh.bRenderCustomDepth and f.backend:status().pendingComponentCleanup==0 then break end
    end
    check(firstReleaseAt and firstReleaseAt<=12,'full live capacity gets a bounded cleanup slot')
    check(pendingAtFirst and pendingAtFirst>450,'closed historical rows cannot force all500 releases ahead of nearby new parts')
    eq(f.backend:status().pendingComponentCleanup,0,'finite old cleanup drains despite fresh admission priority')
    for _,row in ipairs(new)do check(row.mesh.bRenderCustomDepth)end
    eq(f.backend:status().components,512,'historical component accounting remains until normal offer-time compaction')
    local extra=f.record(1,'after-cap-compaction');check(f.backend:offerComponent(f.discovery(extra),'clothing',1))
    assigned(f,13);eq(f.backend:status().components,13,'normal compaction reclaims exact closed capacity')
end)

test('sparse regional assignment flushes within150ms plus one bounded scheduler frame',function()
    local f=B.fixture(true,true);f.ready.componentFieldsBatch=true;f.ready.componentCaptureBatch=true;f.active();check(f.backend:setAreaPreparing(true))
    local first=f.record(1,'sparse-first');check(f.backend:offerComponent(f.discovery(first),'clothing',1))
    for index=1,30 do local row=f.record(1,'far-'..index);check(f.backend:offerComponent(f.discovery(row),'skin',10000))end
    local queuedAt,armedAt
    for _=1,60 do
        advance(f,1);local g=generation(f)
        for _,entry in ipairs(g.records)do if entry.record.mesh==first.mesh and entry.batchQueuedAt then queuedAt=entry.batchQueuedAt end end
        if first.mesh.bRenderCustomDepth then armedAt=f.now;break end
    end
    check(queuedAt and armedAt and armedAt-queuedAt<=.15+2/30+1e-9,'one sparse body cannot wait for the whole region')
end)
print('PASS '..passed..' thermal area contracts; injected native only')
