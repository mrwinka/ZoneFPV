-- Actual production Lua boundaries with injected native identities/tuples.
local function check(v,m)assert(v,m or'check failed')end
local function eq(a,b,m)assert(a==b,(m or'different')..': '..tostring(a)..' ~= '..tostring(b))end
local function prefix(path,tail)
    local h=assert(io.open(path,'rb'));local source=h:read('*a');h:close()
    return assert(load(assert(source:match('^(.-)local passed=0'))..tail,'@'..path))()
end
local A=prefix('tools/thermal-material/prototype/thermal_native_component_adapter_test.lua','return {fixture=fixture}')
ZONEFPV_THERMAL_BACKEND_FIXTURE_ONLY=true
local B=dofile('tools/thermal-material/prototype/thermal_backend_test.lua');ZONEFPV_THERMAL_BACKEND_FIXTURE_ONLY=nil
local Native=dofile('mod/Scripts/thermal_native_port.lua')
local Wire=dofile('mod/Scripts/thermal_wire.lua')
local Leases=dofile('mod/Scripts/thermal_component_lease.lua')
local passed=0
local function test(name,fn)fn();passed=passed+1;print('PASS '..name)end
local function wire(scope,op,action,status,raw)
    local nonce=string.rep('a',32)
    local driver=Wire.new(function(request)
        local seq=request=='ZTW1 HELLO'and 0 or assert(request:match('^ZTW1 %x+ (%d+) '))
        if raw and tonumber(seq)>1 then return raw end
        local result=tonumber(seq)<2 and'true'or'false,"view:status=3;host='..status..'"'
        return '{"nonce":"'..nonce..'","seq":'..seq..',"result":['..result..']}'
    end,function()return 0x10000,0x20000,0x30000 end)
    check(driver:hello(scope));check(driver:dispatch('generationBegin',scope,'generation-1'))
    local args=op=='componentFields'and table.pack('generation-1','c0000000000000001',action,action=='release'and 0 or 242)
        or table.pack('generation-1',action,action=='release'and 0 or 242,{'c0000000000000001'})
    local result=table.pack(driver:dispatch(op,scope,table.unpack(args,1,args.n)))
    return driver,result,args
end
test('only a delivered correlated restoring Deadline mints an exact single-use tuple hint',function()
    local scope={epoch='17',targetProfile='injected'}
    for _,op in ipairs({'componentFields','componentFieldsBatch'})do
        local driver,result,args=wire(scope,op,'release',12)
        eq(result[1],false);check(type(result[3])=='table')
        check(driver:isRestoreRetryHint(result[3],op,scope,args));check(not driver:isRestoreRetryHint(result[3],op,scope,args))
        for _,action in ipairs({'arm','refresh'})do local _,r=wire(scope,op,action,12);eq(r[3],nil)end
        for _,status in ipairs({0,11,13})do local _,r=wire(scope,op,'release',status);eq(r[3],nil)end
        driver,result,args=wire(scope,op,'release',12);args[1]='wrong-generation'
        check(not driver:isRestoreRetryHint(result[3],op,scope,args))
        driver,result,args=wire(scope,op,'release',12)
        check(not driver:isRestoreRetryHint(result[3],op,{epoch='17',targetProfile='injected'},args))
    end
    for _,raw in ipairs({'','{}','{"nonce":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","seq":2,"result":[false,"view:status=3;host=12"]}'})do
        local driver,result=wire(scope,'componentFields','release',12,raw)
        eq(result[3],nil);check(not driver:ready())
    end
    local _,extra=wire(scope,'componentFields','release',12,'{"nonce":"'..string.rep('a',32)..'","seq":2,"result":[false,"view:status=3;host=12",true]}')
    eq(extra[3],true,'extra native value is preserved and cannot become a private hint')
end)
test('actual NativePort and Lease keep unknown ownership on delivered Deadline then close by individual release',function()
    for _,batch in ipairs({false,true})do
        local f=A.fixture();f.scope.epoch='17';f.adapterScope.epoch='17';f.adapterScope.reflection.epoch='17';f.adapterScope.fieldOnly=true
        local prior=f.record.ownership.nativeToken;f.proofs[prior]=nil
        f.record.ownership.nativeToken='c0000000000000001';f.proofs[f.record.ownership.nativeToken]=f.record.ownership
        local driver,reply=wire(f.scope,batch and'componentFieldsBatch'or'componentFields','release',12)
        local dispatch=f.dispatch;local failed=false
        f.port=Native.new(function(op,scope,...)
            local a=table.pack(...)
            if not failed and(op=='componentFields'and a[3]=='release'or op=='componentFieldsBatch'and a[2]=='release')then
                failed=true;return table.unpack(reply,1,reply.n)
            end
            return dispatch(op,scope,...)
        end,{restoreRetryHint=function(...)return driver:isRestoreRetryHint(...)end})
        check(f.port:setScope(f.scope));f.port.ordinaryAllowed=true
        f.adapter=f.port:componentAdapter('generation-1',f.adapterScope)
        local manager=Leases.new(f.adapter,{root='fields',generation='fields',fieldOnly=true})
        local lease=assert(manager:acquire(f.record));check(manager:requestFields(lease,242));check(manager:step(lease))
        check(lease.compoundIntent and lease.compoundOwned==7)
        check(manager:requestFieldsRelease(lease))
        if batch then check(not manager:stepFieldsBatch({lease}))else check(not manager:step(lease))end
        check(lease.compoundIntent and lease.compoundOwned==7 and lease.lastFieldsRetryable and lease.forceSingleRelease)
        check(not manager:retire(lease),'Deadline cannot manufacture owned0 or closure')
        check(manager:requestFieldsRelease(lease));check(not manager:canBatchFields(lease),'next exact release uses the ordinary lane')
        check(manager:step(lease));check(not lease.compoundIntent and lease.compoundOwned==0);check(manager:retire(lease))
    end
end)
test('generic failure exception fabricated hint and selected-scope drift cannot mint restoring retry authority',function()
    for _,fault in ipairs({'generic','exception','fabricated-hint','scope-drift'})do
        local f=A.fixture();f.scope.epoch='17';f.adapterScope.epoch='17';f.adapterScope.reflection.epoch='17';f.adapterScope.fieldOnly=true
        local old=f.record.ownership.nativeToken;f.proofs[old]=nil;f.record.ownership.nativeToken='c0000000000000001';f.proofs[f.record.ownership.nativeToken]=f.record.ownership
        local driver,reply=wire(f.scope,'componentFields','release',12);local dispatch=f.dispatch
        f.port=Native.new(function(op,scope,...)
            local args=table.pack(...)
            if op=='componentFields'and args[3]=='release'then
                if fault=='exception'then error('native delivery uncertain')end
                if fault=='scope-drift'then f.scope.camera='changed';return table.unpack(reply,1,reply.n)end
                return false,'view:status=3;host=12',fault=='fabricated-hint'and{}or nil
            end
            return dispatch(op,scope,...)
        end,{restoreRetryHint=function(...)return driver:isRestoreRetryHint(...)end})
        check(f.port:setScope(f.scope));f.port.ordinaryAllowed=true;f.adapter=f.port:componentAdapter('generation-1',f.adapterScope)
        local manager=Leases.new(f.adapter,{root='fields',generation='fields',fieldOnly=true});local lease=assert(manager:acquire(f.record))
        check(manager:requestFields(lease,242));check(manager:step(lease));check(manager:requestFieldsRelease(lease));check(not manager:step(lease))
        check(lease.compoundIntent and lease.compoundOwned==7);check(not lease.lastFieldsRetryable and not lease.forceSingleRelease,fault)
    end
end)
test('capture batch validates a complete prefix before adopting any result and scope loss returns no captures',function()
    for _,fault in ipairs({'good','opaque-good','order','truncated','address','owner','mesh','path','status','wrong-success-status','scope','fallback-record'})do
        local f=B.fixture(false,true);f.active();local rows={f.record(1,'npc'),f.record(1,'npc')}
        local port=Native.new(f.dispatch);check(port:setScope(f.scope));port.ordinaryAllowed=true
        f.captureBatchReply=function(result)
            if fault=='order'then result.items[1],result.items[2]=result.items[2],result.items[1]
            elseif fault=='truncated'then result.items[2]=nil
            elseif fault=='address'then result.items[2].record.ownership.identity.address=999
            elseif fault=='owner'then result.items[2].record.ownership.owner.address=999
            elseif fault=='mesh'then result.items[2].record.mesh={}
            elseif fault=='path'then result.items[2].record.ownership.path={{}}
            elseif fault=='status'then result.items[2].providerStatus=99
            elseif fault=='wrong-success-status'then result.items[2].providerStatus=9
            elseif fault=='scope'then f.scope.camera='changed'
            elseif fault=='fallback-record'then result.items[2].ok=false;result.items[2].fallback=true
            elseif fault=='opaque-good'then
                for index,item in ipairs(result.items)do
                    local source=item.record.ownership;local p={}
                    for k,v in pairs(source)do p[k]=v end
                    for _,key in ipairs({'identity','owner'})do local id={};for k,v in pairs(source[key])do id[k]=v end;id.object='o000000000000000'..index..key;p[key]=id end
                    item.record={mesh=p.identity.object,ownership=p}
                end
            end
            return result
        end
        local result=port:captureBatch('test-generation',{f.discovery(rows[1]),f.discovery(rows[2])})
        if fault=='good'or fault=='opaque-good'then check(result and result.consumed==2 and result.items[2].record)
        else eq(result,nil,fault)end
        eq(f.stencilWrites,nil,'capture is not a field writer')
    end
end)
test('two native captures per prefix reduce actual scheduler RPCs without changing cold fallback behavior',function()
    for _,fallback in ipairs({false,true})do
        local f=B.fixture(true,true);f.ready.componentFieldsBatch=true;f.ready.componentCaptureBatch=true;f.active()
        local rows={};for index=1,12 do rows[index]=f.record(1,'near-NPC');check(f.backend:offerComponent(f.discovery(rows[index]),'clothing',1))end
        if fallback then f.captureBatchFallback={[rows[3].mesh]=true}end
        f.hook=function()f.clock=f.clock+.009 end
        local completed
        for frame=1,180 do f.step(frame/30);if f.backend:status().assignedSlots==12 and not f.backend:status().logicalPhasePending then completed=frame;break end end
        check(completed);check(f.count('componentCaptureBatch')>=6 and f.count('componentCaptureBatch')<=7)
        eq(f.count('componentCapture'),fallback and 1 or 0)
        print('TRACE batchCapture12 fallback='..tostring(fallback)..' completionFrames='..completed..' nativeBatchCaptures='..f.count('componentCaptureBatch')..' scalarCaptures='..f.count('componentCapture'))
    end
end)
test('capture prefix zero deferral keeps untouched queued attempts and old capability uses scalar capture',function()
    for _,batch in ipairs({false,true})do
        local f=B.fixture(true,true);f.ready.componentFieldsBatch=true;f.ready.componentCaptureBatch=batch;f.active()
        local rows={f.record(1,'npc'),f.record(1,'npc')};for _,row in ipairs(rows)do check(f.backend:offerComponent(f.discovery(row),'clothing',1))end
        if batch then
            f.captureBatchDeferred=true
            for frame=1,16 do f.step(frame/30)end
            local s=f.backend:status();eq(s.assignedSlots,0);eq(s.captureCalls,0);eq(s.captureFailures,0);eq(s.exhaustedCaptures,0)
            check(s.captureBatchDeferred>0);f.captureBatchDeferred=nil
        end
        for frame=17,150 do f.step(frame/30);if f.backend:status().assignedSlots==2 then break end end
        eq(f.backend:status().assignedSlots,2)
        if batch then eq(f.count('componentCapture'),0)else eq(f.count('componentCaptureBatch'),0);eq(f.count('componentCapture'),2)end
    end
end)
test('capture batch wire marshals ordered candidates and rejects malformed dense arrays before native dispatch',function()
    local calls={};local nonce=string.rep('a',32)
    local driver=Wire.new(function(request)
        calls[#calls+1]=request;local seq=request=='ZTW1 HELLO'and 0 or assert(request:match('^ZTW1 %x+ (%d+) '))
        return '{"nonce":"'..nonce..'","seq":'..seq..',"result":[true]}'
    end,function()return 0x10000,0x20000,0x30000 end)
    local scope={epoch='17',targetProfile='test'};check(driver:hello(scope));check(driver:dispatch('generationBegin',scope,'generation-1'))
    local rows={{component=0x40000,owner=0x50000},{component=0x60000,owner=0x70000}}
    check(driver:dispatch('componentCaptureBatch',scope,'generation-1',rows))
    check(calls[#calls]:match(' componentCaptureBatch 10000 20000 30000 2 40000 50000 60000 70000$'))
    local before=#calls;local getters=0
    local malformed={{},{[2]=rows[2]},setmetatable(rows,{}),{rows[1],rows[1]},{{component=0,owner=0x50000}},
        {rows[1],extra=true},{{component=0x40000,owner={GetAddress=function()getters=getters+1;return 0 end}}}}
    for _,value in ipairs(malformed)do check(not driver:dispatch('componentCaptureBatch',scope,'generation-1',value))end
    eq(#calls,before);eq(getters,1)
    local longScope={epoch=string.rep('e',64),targetProfile='test'};local generation=string.rep('g',64)
    local long=Wire.new(function(request)
        check(#request<=512,'two practical production captures must fit unchanged native STRING512')
        local seq=request=='ZTW1 HELLO'and 0 or assert(request:match('^ZTW1 %x+ (%d+) '))
        return '{"nonce":"'..nonce..'","seq":'..seq..',"result":[true]}'
    end,function()return 0x7fffffffff00,0x7fffffffff08,0x7fffffffff10 end)
    check(long:hello(longScope));check(long:dispatch('generationBegin',longScope,generation))
    check(long:dispatch('componentCaptureBatch',longScope,generation,{{component=0x7fffffffff18,owner=0x7fffffffff20},{component=0x7fffffffff28,owner=0x7fffffffff30}}))
end)
test('production advisory queue remains unready and performs zero native captures or setters throughout Pending',function()
    local f=B.fixture(true,true)
    f.backend=dofile('mod/Scripts/thermal_backend.lua').new(f.dispatch,{cooperative=true,fieldOnly=true,nativeCandidateQueue=true,clock=function()return 0 end})
    local row=f.record(1,'pending-NPC');f.beginReply={contract=Native.CONTRACT,status='Pending',step=0,prepareOnly=true}
    f.prepareReply=f.beginReply;check(f.backend:start(f.scope,3))
    check(f.backend:status().nativeCandidateQueue and not f.backend:status().nativeComponentCapture)
    check(f.backend:offerComponent(f.discovery(row),'clothing',1))
    for frame=1,20 do f.step(frame/30)end
    eq(f.count('componentCapture'),0);eq(f.count('componentCaptureBatch'),0);eq(f.count('componentFields'),0);eq(f.count('componentFieldsBatch'),0)
    eq(f.stencilWrites,nil);check(not f.backend:status().active and not f.backend:status().nativeComponentCapture)
    f.beginReply=nil;f.prepareReply={contract=Native.CONTRACT,status='Pending',step=1,prepareOnly=false}
    f.untilState('armed');check(f.backend:activate());f.untilState('active')
    for frame=21,100 do f.step(frame/30);if f.backend:status().assignedSlots==1 then break end end
    eq(f.backend:status().assignedSlots,1);eq(f.count('componentCapture'),1);check(f.backend:status().nativeComponentCapture)
    check(not B.fixture(true,true).backend:status().nativeCandidateQueue,'injected backends need explicit advisory policy')
end)
local V=prefix('tests/thermal_vision_integration_test.lua','return {fixture=fixture,fieldComponent=fieldComponent,untouched=untouched,f=f,vision=vision}')
test('advisory leaf candidates still require actual Backend Port capture before fields for foreign stale or world-lost parts',function()
    for _,fault in ipairs({'foreign-attachment','transferred-owner','stale-leaf','world-loss'})do
        local a=V.fixture();local n=B.fixture(true,true);n.ready.componentFieldsBatch=true;n.ready.componentCaptureBatch=true
        local identity,matches=n.identity,n.matches
        n.identity=function(o)if type(o.GetAddress)=='function'then return {address=o:GetAddress(),class=o:GetClass():GetAddress(),serial=o:GetAddress()+1000,name=o:GetFName(),object=o}end;return identity(o)end
        n.matches=function(id,o)
            if o and type(o.GetAddress)=='function'then
                if not o:IsValid()then return false end;local now=n.identity(o)
                return id and id.address==now.address and id.class==now.class and id.serial==now.serial and id.name==now.name
            end
            return matches(id,o)
        end
        n.scope.session=a.session;a.options.scope=function(s)if s==a.session and a.view then return n.scope end end
        local body=V.fieldComponent(a,{x=100,name='NPC:CharacterMesh0',assetName='/Game/SK_ful_near.SK_ful_near'})
        body.entry.actor.RootComponent=body.mesh
        local bad=V.fieldComponent(a,{x=100,type=3,actor=body.entry.actor,name='NPC:Cloth',assetName='/Game/SK_clo_near.SK_clo_near'})
        local good=V.fieldComponent(a,{x=100,type=3,actor=body.entry.actor,name='NPC:ClothPeer',assetName='/Game/SK_clo_near.SK_clo_near'})
        bad.mesh.parent=body.mesh;good.mesh.parent=body.mesh;local rows={body,bad,good};local proofs={}
        for _,row in ipairs(rows)do
            local mesh=row.mesh;mesh.bRenderCustomDepth=false;mesh.CustomDepthStencilValue=18;mesh.CustomDepthStencilWriteMask=4
            local h='component-'..mesh:GetAddress();local p={identity=n.identity(mesh),owner=n.identity(body.entry.actor),root='near-root',rootToken='near-root',world='world-1',path={},nativeToken=h}
            n.proofs[h]=p;proofs[mesh]=p
        end
        function body.entry.actor:K2_GetComponentsByClass()return {body.mesh,bad.mesh,good.mesh}end
        local foreign=V.f.object();function foreign:GetWorld()return a.session.world end
        local captureRejected,badFieldCalls=0,0;local dispatch=n.dispatch
        -- Independent injected native graph witness. This is not a CPU/GPU or
        -- C++ proof: actual provider full-graph tests run in native suite.
        local function current(mesh)
            local p=proofs[mesh]
            return p and n.matches(p.identity,mesh)and mesh:GetOwner()==p.owner.object
                and(mesh==body.mesh or mesh:GetAttachParent()==body.mesh)
                and(mesh~=bad.mesh or fault~='world-loss')
        end
        local function guarded(op,scope,...)
            local args=table.pack(...)
            if op=='componentCapture'then
                local mesh=args[2].component
                if mesh==bad.mesh and fault=='stale-leaf'then mesh.fname='RecycledLeaf'end
                if not current(mesh)then captureRejected=captureRejected+1;return nil end
            elseif op=='componentFields'then
                local p=n.proofs[args[2]];if p and p.identity.object==bad.mesh then badFieldCalls=badFieldCalls+1 end
                if p and not current(p.identity.object)then return {ok=false,reason='native graph changed',owned=0}end
            end
            return dispatch(op,scope,...)
        end
        n.dispatch=guarded;a.options.driver.dispatch=function(_,...)return guarded(...)end
        a.options.backend=function(wrapped)
            n.backend=dofile('mod/Scripts/thermal_backend.lua').new(wrapped,{cooperative=true,fieldOnly=true,nativeCandidateQueue=true,clock=function()return 0 end});return n.backend
        end
        if fault=='foreign-attachment'then bad.mesh.parent=foreign elseif fault=='transferred-owner'then bad.mesh.owner=foreign end
        n.beginReply={contract=Native.CONTRACT,status='Pending',step=0,prepareOnly=true};n.prepareReply=n.beginReply
        a.view=true;check(V.vision.apply(a.session,3,V.f.log));a.run(40)
        eq(n.count('componentCapture'),0);eq(n.count('componentCaptureBatch'),0);eq(n.stencilWrites,nil)
        check(a.session.vision.nativeCandidateWarmSlices>0 and n.backend:status().records>=2,'cold advisory candidates must queue without Ready')
        n.beginReply=nil;n.prepareReply={contract=Native.CONTRACT,status='Pending',step=1,prepareOnly=false};a.run(160)
        check(captureRejected>0,fault..' must reach native rejection, not silently omit discovery')
        eq(badFieldCalls,0,fault..' cannot get a field lease');eq(bad.mesh.bRenderCustomDepth,false);eq(bad.mesh.CustomDepthStencilValue,18)
        check(body.mesh.bRenderCustomDepth and good.mesh.bRenderCustomDepth,fault..' must preserve current peer coverage')
        for _,row in ipairs(rows)do V.untouched(row)end
        print('TRACE advisory '..fault..' rejectedCaptures='..captureRejected..' badFieldCalls='..badFieldCalls..' goodPeer=true')
    end
end)
test('actual Vision RPC wrapper preserves return arity while fixed timing counters add no dispatches',function()
    local a=V.fixture();local calls,time=0,0;local marker={}
    a.options.driver.dispatch=function(_,op,scope,...)calls=calls+1;time=time+.009;return false,'delivered failure',marker,nil,'tail'end
    local originalClock=V.vision.clock;V.vision.clock=function()return time end
    a.start(3);local g=a.session.vision;local before=calls
    local response=table.pack(a.dispatch('componentCapture',{},'generation-1',{}))
    eq(response.n,5);eq(response[1],false);eq(response[2],'delivered failure');eq(response[3],marker);eq(response[5],'tail');eq(calls,before+1)
    eq(g.nativeRpcTiming.calls,1);check(math.abs(g.nativeRpcTiming.total-.009)<1e-10);eq(g.nativeRpcTiming.maximumOp,'componentCapture')
    a.dispatch('arbitrary user label',{});eq(g.nativeRpcTiming.calls,1);eq(g.nativeRpcTiming.ops['arbitrary user label'],nil)
    V.vision.clock=function()error('clock unavailable')end
    response=table.pack(a.dispatch('componentCapture',{}));eq(response.n,5);eq(response[3],marker);eq(g.nativeRpcTiming.calls,1)
    V.vision.clock=originalClock;eq(calls,before+3)
end)
print('PASS '..passed..' actual Lua NPC boundary contracts; injected native only')
