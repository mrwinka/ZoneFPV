-- Injected orchestration contracts; no native/UE/GC/pixel execution.
local here=assert(debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])'))
local runtime=here..'../../../mod/Scripts/'
local Backend=dofile(runtime..'thermal_backend.lua')
local Pool=dofile(here..'material_retention_pool.lua')
local Adapter=dofile(here..'ue_component_adapter_v2.lua')
local Native=dofile(runtime..'thermal_native_port.lua')
local function copy(v)if type(v)~='table'then return v end;local r={};for k,x in pairs(v)do r[k]=copy(x)end;return r end
local function check(v,m)assert(v,m or 'check failed')end
local function eq(a,b,m)assert(a==b,(m or 'different')..': '..tostring(a)..' ~= '..tostring(b))end
local function same(a,b)
    if not a or not b then return a==b end
    local x,y=a.identity,b.identity
    return a.key==b.key and x.address==y.address and x.class==y.class and x.serial==y.serial and x.name==y.name
end
local function fixture(cooperative,fieldOnly)
    local f={scope={epoch='world-1',targetProfile='injected'},cells={},cellTickets={},proofs={},objects={},events={},current=true,nextID=100,clock=0,ticketSerial=0,customDepth=3,nativeReleased={},nativeRetired={}}
    function f.object(name)
        f.nextID=f.nextID+1;local o={address=f.nextID,class=2,serial=f.nextID+1000,name=name,alive=true}
        f.objects[o.address]=o;return o
    end
    function f.identity(o)
        check(o and o.alive,'stale object queried')
        return {address=o.address,class=o.class,serial=o.serial,name=o.name,object=o}
    end
    function f.desc(o)return {key='object-'..o.address,identity={address=o.address,class=o.class,serial=o.serial,name=o.name}}end
    function f.matches(id,o)return o and o.alive and id.address==o.address and id.class==o.class and id.serial==o.serial and id.name==o.name end
    f.proof={verified=true,current=true,private=true,rootOwned=true,transient=true,schema=1,capacity=2177,
        holderClass=Pool.specification().holderClass,property='RetainedMaterials',arrayClass='FArrayProperty',innerClass='/Script/Engine.MaterialInterface',
        holderKey='private-holder',generation='holder-1',rootLease='owned-root',identity={address=8,class=9,name='holder',serial=10}}
    f.system=f.object('system')
    local functions=Adapter.specification();for _,v in pairs(functions)do v.source='target_reflection'end
    f.ready={contract='ZoneFPV.ThermalWriter/1',writerPermission='Verified',ready=true,holderCapacity=2177,
        encoderParameter='EncodedTemperature',system=f.system,systemIdentity=f.identity(f.system),
        reflection={trusted=true,epoch='world-1',targetProfile='injected',functions=functions,
            stencilMask={source='target_reflection',path='/Script/Engine.ERendererStencilMask',name='ERSM_Default',representation='integer',
                bindingVerified=true,value=7,validValues={[4]=true,[7]=true}}}}
    local function tx(index,operation,expected,value,nativeTicket)
        local before=f.cells[index]and f.desc(f.cells[index])or nil
        local matched=operation=='hold'and before==nil or operation=='clear'and(before==nil or same(before,expected))or operation=='verify'and same(before,expected)
        if operation~='hold'then matched=matched and nativeTicket==f.cellTickets[index]end
        local wrote=false
        local resultTicket=nativeTicket
        if matched and operation~='verify'then
            if operation=='hold'then
                f.ticketSerial=f.ticketSerial+1;resultTicket='native-acquire-'..f.ticketSerial;f.cellTickets[index]=resultTicket
                check(same(f.desc(value.object),value),'same-Call source capture differs')
                f.cells[index]=value.object
            else f.cells[index]=nil end;wrote=true
        end
        return {proof=copy(f.proof),index=index,readback=true,matched=matched,writeAttempted=wrote,setterOK=true,
            before=before,after=f.cells[index]and f.desc(f.cells[index])or nil,nativeTicket=resultTicket}
    end
    local caller=coroutine.running()
    function f.dispatch(op,scope,...)
        if cooperative then eq(coroutine.running(),caller,'all real RPCs must run on original Lua state')end
        f.lastScope=scope
        if not f.inBatch then
            f.events[#f.events+1]={op=op,args=table.pack(...),scope=scope}
            if f.hook then f.hook(op,...)end
        end
        local reply=f.rpcReplies and f.rpcReplies[op]
        if reply then return table.unpack(reply,1,reply.n)end
        if op=='contextCurrent'then return f.current and scope.epoch==f.scope.epoch end
        if op=='generationPrepare'then return f.prepareReply or{contract=Native.CONTRACT,status='Pending',step=f.backend:status().bootstrapProgress,prepareOnly=false}end
        if op=='generationBegin'then if f.beginReply then return f.beginReply end;return f.ready end
        if op=='holderSnapshot'then local p=copy(f.proof);p.current=f.holderCurrent~=false;return p end
        if op=='materialCandidate'then local o=...;local d=f.desc(o);d.object=o;return d end
        if op=='holderTransact'then local _,index,operation,expected,value,nativeTicket=...;return tx(index,operation,expected,value,nativeTicket)end
        if op=='materialCreateAndHold'then
            local _,index,spec=...;check(not f.cells[index],'create cell must be empty')
            if f.createBefore then f.createBefore(index,spec)end
            local o=f.object(spec.tier or 'compositor')
            o.kind=spec.kind;o.rootToken=spec.rootToken
            o.vector=spec.kind=='encoder'and{({skin=.9,clothing=.65,gear=.4,metal=.2})[spec.tier],.0625,.9375,1}or nil
            f.cells[index]=o
            f.ticketSerial=f.ticketSerial+1;f.cellTickets[index]='native-acquire-'..f.ticketSerial
            if f.createThrow then error('construction applied then error')end
            local d=f.desc(o)
            local result={created=true,object=o,after=d,before=nil,proof=copy(f.proof),index=index,
                readback=not f.createReadbackBad,matched=true,writeAttempted=true,setterOK=true,nativeTicket=f.cellTickets[index]}
            if f.createResultHook then f.createResultHook(result)end
            return result
        end
        if op=='identityCandidate'then return f.identity(...)end
        if op=='identityCurrent'then return f.matches(...)end
        if op=='materialConfigure'then
            local _,object=...
            if f.configReply then if f.configReply.status=='Verified'then object.configured=true end;return f.configReply end
            object.configured=true;return {status='Verified',step=1}
        end
        if op=='componentCaptureBatch'then
            local generation,candidates=...;local consumed=f.captureBatchDeferred and 0 or math.min(2,#candidates)
            local result={consumed=consumed,items={},deferred=consumed<#candidates}
            for index=1,consumed do
                f.inBatch=true;local row=candidates[index]
                local fallback=f.captureBatchFallback and f.captureBatchFallback[row.component]
                local record=not fallback and f.dispatch('componentCapture',scope,generation,row)or nil
                f.inBatch=nil
                result.items[index]={index=index,ok=record~=nil,providerStatus=record and 2 or fallback and 17 or 9,fallback=fallback==true,record=record}
            end
            if f.captureBatchReply then return f.captureBatchReply(result,candidates)end
            return result
        end
        if op=='componentCapture'then
            local _,candidate=...
            for _,p in pairs(f.proofs)do if p.identity.object==candidate.component and p.owner.object==candidate.owner then
                for _,q in ipairs(f.fieldQuarantineLedger or{})do if f.matches(q.identity,p.identity.object)then return nil end end
                return {mesh=p.identity.object,ownership=p}
            end end
            return nil
        end
        if op=='componentCurrent'then
            local _,token,restoring=...;local p=assert(f.proofs[token])
            return f.current and f.matches(p.identity,p.identity.object)and f.matches(p.owner,p.owner.object)
                and p.world=='world-1'and(restoring or f.cameraActive==true and f.invalidRoot~=p.root)
        end
        if op=='componentRetire'then
            local _,token=...
            if f.nativeRetired[token]then return true end
            if not f.nativeReleased[token]then return false end
            for _,field in pairs(f.tupleNative[token]or{})do if field.owned then return false end end
            f.nativeRetired[token]=true;return true
        end
        if op=='componentFieldsBatch'then
            local generation,action,tag,handles=...
            local consumed=f.batchDeferred and 0 or math.min(f.batchPrefix or 3,#handles)
            local result={consumed=consumed,items={},deferred=consumed<#handles}
            for index=1,consumed do
                local handle=handles[index];f.inBatch=true
                local item
                if f.batchFallback and f.batchFallback[handle]then
                    item={ok=false,reason='moderate path fallback',owned=0,fallback=true}
                else item=f.dispatch('componentFields',scope,generation,handle,action,tag)end
                local retired=false
                if action=='release'and item and item.ok and item.owned==0 then retired=f.dispatch('componentRetire',scope,generation,handle)end
                f.inBatch=nil
                result.items[index]={handle=handle,ok=item and item.ok==true,reason=item and item.reason or'unknown',owned=item and item.owned or 0,
                    changed=item and item.ok==true,retired=retired==true,fallback=item and item.fallback==true}
                if result.items[index].fallback then result.items[index].changed=false end
            end
            if f.batchReply then return f.batchReply(result,action,handles)end
            return result
        end
        if op=='componentFields'then
            local _,token,action,tag=...;local p=f.proofs[token];local restoring=action=='release'
            if f.nativeRetired[token]then return nil end
            if not restoring then f.nativeReleased[token]=nil end
            f.tupleNative=f.tupleNative or{};local lease=f.tupleNative[token]or{};f.tupleNative[token]=lease
            local names={'CustomDepthStencilWriteMask','CustomDepthStencilValue','bRenderCustomDepth'}
            local function owned()local n=0;for i,name in ipairs(names)do if lease[name]and lease[name].owned then n=n+2^(3-i)end end;return n end
            local current=p and f.current and scope.epoch==f.scope.epoch and f.matches(p.identity,p.identity.object)
                and f.matches(p.owner,p.owner.object)and p.world=='world-1'
            if not current or not restoring and(not f.cameraActive or f.invalidRoot==p.root)then return {ok=false,reason='stale native component',owned=owned()}end
            if not restoring and f.customDepth~=3 then return {ok=false,reason='custom depth3 required',owned=owned()}end
            local o=p.identity.object;local before={};for _,name in ipairs(names)do before[name]=o[name]end
            for step=1,3 do local name=names[restoring and 4-step or step];local field=lease[name]
                if not f.current or scope.epoch~=f.scope.epoch or not f.matches(p.identity,o)or not f.matches(p.owner,p.owner.object)then
                    return {ok=false,reason='native scope changed during tuple',owned=owned()}
                end
                local expected=before[name];local wanted
                if restoring then wanted=field and field.original else wanted=name=='bRenderCustomDepth'and true or(name=='CustomDepthStencilValue'and tag or 7)end
                if restoring and field and field.owned and expected~=field.written then field.owned=false
                elseif not restoring or field and field.owned then
                    if expected~=wanted then
                        field=field or{};lease[name]=field
                        if not field.captured or expected~=field.written then field.original=expected;field.captured=true end
                        field.written=wanted;field.owned=true
                        o[name]=wanted;f.stencilWrites=(f.stencilWrites or 0)+1
                        if f.fieldAfter then f.fieldAfter(token,name,wanted,restoring)end
                        if restoring then field.owned=false end
                    end
                end
            end
            if restoring and owned()==0 then f.nativeReleased[token]=true end
            return {ok=true,reason='verified',owned=owned()}
        end
        if fieldOnly and(op=='componentRead'or op=='componentReplaceField')then
            local args=table.pack(...);local p=f.proofs[args[2]]
            local current=p and f.current and scope.epoch==f.scope.epoch and f.matches(p.identity,p.identity.object)
                and f.matches(p.owner,p.owner.object)and p.world=='world-1'
            if not current or op=='componentReplaceField'and args[6]~=true and(not f.cameraActive or f.invalidRoot==p.root)then
                if op=='componentRead'then return false,'stale native component'end
                return {ok=false,reason='stale native component'}
            end
        end
        if op=='componentRead'then local _,token,name=...;if f.readReply then return f.readReply(scope,token,name)end;return true,f.proofs[token].identity.object[name]end
        if op=='componentReplaceField'then
            local _,token,name,expected,value,restoring=...;local o=f.proofs[token].identity.object
            if o[name]~=expected then return {ok=false,reason='field changed',actual=o[name]}end
            o[name]=value;f.stencilWrites=(f.stencilWrites or 0)+1
            if f.fieldAfter then f.fieldAfter(token,name,value,restoring)end
            return {ok=true}
        end
        if op=='componentReplaceMaterial'then
            local _,token,index,expected,value,_,binding=...;local o=f.proofs[token].identity.object
            check(binding.null or binding.role=='original'and binding.nativeTicket==f.cellTickets[binding.index]
                and same(f.desc(f.cells[binding.index]),binding.descriptor),'coarse setter must reprove original cell')
            local actual=o.materials[index]
            if actual~=expected.object then return {ok=false,reason='source changed',actual=actual}end
            if value.object and value.object.kind=='encoder'then check(value.object.configured);eq(value.object.rootToken,f.proofs[token].rootToken,'cross-root encoder rejected')end
            o.materials[index]=value.object;f.materialWrites=(f.materialWrites or 0)+1;return {ok=true}
        end
        if op=='componentInvoke'then
            local _,token,name,a,b=...;local o=token~='@system'and f.proofs[token].identity.object or f.system
            if name=='GetConsoleVariableIntValue'then eq(a,'r.CustomDepth');return true,f.customDepth end
            if name=='GetNumMaterials'then return true,o.numMaterials end
            if name=='GetMaterial'then return true,o.materials[a]end
            if name=='SetMaterial'then o.materials[a]=b;f.materialWrites=(f.materialWrites or 0)+1;return true end
            local field=({SetRenderCustomDepth='bRenderCustomDepth',SetCustomDepthStencilValue='CustomDepthStencilValue',SetCustomDepthStencilWriteMask='CustomDepthStencilWriteMask'})[name]
            check(field,'unknown method');o[field]=a;f.stencilWrites=(f.stencilWrites or 0)+1;return true
        end
        if op=='camera'then
            local _,action,material,mode=...
            if action=='stage'then eq(mode,0);f.row=true;f.cameraActive=false;return true end
            if action=='activate'then check(f.row);check(material.kind=='compositor'and material.configured);f.cameraActive=true;f.mode=mode;return true end
            if action=='verify'then return f.cameraActive and not f.cameraDrift end
            if action=='remove'then
                if f.neutralFailed then return false end
                f.row=false;f.cameraActive=false;return true
            end
        end
        if op=='neutralizeEncoder'then
            local _,o=...;check(o.kind=='encoder');if f.neutralFailed then return false end
            o.vector={.5,.5,.5,1};return true
        end
        if op=='generationQuarantine'then
            if not f.allowFieldQuarantine or not f.current or f.row or next(f.cells)or f.quarantineUnknown then return nil end
            local pending={}
            for token,lease in pairs(f.tupleNative or{})do
                local owned=false;for _,field in pairs(lease)do owned=owned or field.owned end
                if owned then pending[#pending+1]={token=token,identity=copy(f.proofs[token].identity),fields=copy(lease)}end
            end
            if #pending==0 or #(f.fieldQuarantineLedger or{})+#pending>512 then return nil end
            f.fieldQuarantineLedger=f.fieldQuarantineLedger or{}
            for _,q in ipairs(pending)do f.fieldQuarantineLedger[#f.fieldQuarantineLedger+1]=q end
            f.tupleNative={};f.quarantineEnds=(f.quarantineEnds or 0)+1
            return {closed=true,quarantined=true,fieldDebt=#pending}
        end
        if op=='generationEnd'then f.ends=(f.ends or 0)+1;return true end
        error('unsupported operation '..op)
    end
    f.backend=Backend.new(f.dispatch,{clock=function()return f.clock end,cooperative=cooperative==true,fieldOnly=fieldOnly==true})
    function f.record(count,root)
        local o=f.object('mesh');o.numMaterials=count or 2;o.materials={}
        for i=0,o.numMaterials-1 do o.materials[i]=f.object('original-'..i)end
        o.bRenderCustomDepth=false;o.CustomDepthStencilValue=18;o.CustomDepthStencilWriteMask=4
        local owner=f.object('npc')
        local nativeRoot=type(root)=='table'and('native-root-'..owner.address)or root or'npc-root'
        local proof={identity=f.identity(o),owner=f.identity(owner),root=nativeRoot,rootToken=nativeRoot,world='world-1',path={},nativeToken='component-'..o.address}
        f.proofs[proof.nativeToken]=proof
        local discovery=proof
        if type(root)=='table'then discovery={identity=proof.identity,owner=proof.owner,root=root,path={}}end
        return {mesh=o,ownership=discovery}
    end
    function f.step(now,scope)
        if now~=nil then f.now=now end
        local before=#f.events;local a,b=f.backend:step(scope or f.scope,f.now or 0)
        if cooperative then check(#f.events-before<=(fieldOnly and f.ready.componentFieldsBatch==true and 2 or 1),
            'actual RPC count remains bounded on the original EngineTick state')end
        return a,b
    end
    function f.untilState(want,limit)
        for _=1,limit or 1000 do
            if f.backend:status().state==want then return end
            f.step()
        end
        error('did not reach '..want..'; '..f.backend:status().state..' '..tostring(f.backend:status().reason))
    end
    function f.active()check(f.backend:start(f.scope,3));f.untilState('armed');check(f.backend:activate());f.untilState('active')end
    function f.discovery(native,root)
        return {mesh=native.mesh,ownership={identity=native.ownership.identity,owner=native.ownership.owner,
            root=root or native.ownership.root,path={}}}
    end
    function f.count(op)local n=0;for _,e in ipairs(f.events)do if e.op==op then n=n+1 end end;return n end
    return f
end
if rawget(_G,'ZONEFPV_THERMAL_BACKEND_FIXTURE_ONLY')then return {fixture=fixture}end
local passed=0
local focus=os.getenv('ZONEFPV_BACKEND_TEST_FOCUS')
local function test(name,fn)if focus and not name:find(focus,1,true)then return end;fn();passed=passed+1;print('PASS '..name)end
local function assigned(f,count)
    for _=1,1800 do
        local status=f.backend:status()
        if status.assignedSlots==count and not status.logicalPhasePending then return end
        f.step()
    end
    error('did not assign '..count..' slots')
end
local function upvalue(fn,wanted)
    for index=1,32 do local name,value=debug.getupvalue(fn,index);if not name then break end;if name==wanted then return value end end
    error('missing fixture bookkeeping upvalue '..wanted)
end
local function retired(f,group)
    for _=1,1800 do if group.state=='retired'and not f.backend:status().logicalPhasePending then return end;f.step()end
    error('root did not finish existing cleanup: '..tostring(group.state))
end
test('adversarial repeat audits cannot starve fresh same-root slots or next-root records',function()
    for _,cooperative in ipairs({false,true})do
        local f=fixture(cooperative);f.active();local old=f.record(2,'persistent-root');check(f.backend:offer(old,0,'skin'));assigned(f,1)
        local fresh=f.record(1,'fresh-root');check(f.backend:offer(old,1,'gear'));check(f.backend:offer(fresh,0,'metal'))
        local generation=upvalue(f.backend.status,'g');local requests=0
        for _=1,1800 do
            if generation.records[2].state=='active'and generation.records[3].state=='active'then break end
            if f.backend:audit(old,0)then requests=requests+1 end
            f.step()
        end
        check(requests>0,'old active entry was repeatedly offered for audit')
        eq(generation.records[2].state,'active','fresh existing-root slot must progress despite audits')
        eq(generation.records[3].state,'active','next fresh root must progress despite audits')
        eq(f.backend:status().cursor,4,'fresh admission cursor never rewinds for audit work')
        eq(old.mesh.materials[1].kind,'encoder');eq(fresh.mesh.materials[0].kind,'encoder');eq(f.count('materialCreateAndHold'),4)
        f.backend:stop();f.untilState('idle',1800);eq(f.backend:status().claims,0);eq(f.backend:status().quarantined,0)
    end
end)
test('deduplicated FIFO lets distinct audits finish alongside fresh admission',function()
    for _,cooperative in ipairs({false,true})do
        local f=fixture(cooperative);f.active();local old=f.record(3,'persistent-root')
        check(f.backend:offer(old,0,'skin'));check(f.backend:offer(old,1,'clothing'));assigned(f,2)
        local fresh=f.record(1,'fresh-root');check(f.backend:offer(old,2,'gear'));check(f.backend:offer(fresh,0,'metal'))
        check(f.backend:audit(old,0));check(f.backend:audit(old,1));check(not f.backend:audit(old,0));check(not f.backend:audit(old,1))
        local generation=upvalue(f.backend.status,'g');eq(f.backend:status().pendingAudits,2);eq(f.backend:status().cursor,3)
        for _=1,1800 do
            if generation.records[2].state=='active'and generation.records[3].state=='active'and generation.records[4].state=='active'then break end
            f.backend:audit(old,0) -- an earlier mesh repeatedly rescanned cannot displace the second queued audit
            check(f.backend:status().pendingAudits<=2);f.step()
        end
        eq(generation.records[2].state,'active','second exact audit cannot starve behind repeated first-mesh offers')
        eq(generation.records[3].state,'active');eq(generation.records[4].state,'active');eq(f.backend:status().cursor,5)
        eq(f.count('materialCreateAndHold'),5);f.backend:stop();f.untilState('idle',2000);eq(f.backend:status().claims,0)
    end
end)
test('stop or root retirement cancels audit references while existing lease cleanup remains exact',function()
    for _,kind in ipairs({'stop','retire'})do
        local f=fixture(true);f.active();local a,b=f.record(1,'audit-A'),f.record(1,'audit-B');local originalA,originalB=a.mesh.materials[0],b.mesh.materials[0]
        check(f.backend:offer(a,0,'skin'));check(f.backend:offer(b,0,'metal'));assigned(f,2)
        check(f.backend:audit(a,0));check(f.backend:audit(b,0));local generation=upvalue(f.backend.status,'g');local groupA=generation.byRoot['audit-A']
        if kind=='stop'then
            for _=1,100 do if generation.auditActive and f.backend:status().logicalPhasePending then break end;f.step()end
            check(generation.auditActive~=nil and f.backend:status().logicalPhasePending);local calls=#f.events
            check(f.backend:stop('audit pending'));eq(#f.events,calls);eq(f.backend:status().pendingAudits,0)
        else
            check(f.backend:retireRoot('audit-A','audit queued'));retired(f,groupA);local first=#f.events+1
            for _=1,1200 do if generation.records[2].state=='active'and not generation.records[2].auditQueued and f.backend:status().pendingAudits==0 then break end;f.step()end
            eq(f.backend:status().pendingAudits,0);eq(generation.records[2].state,'active')
            for index=first,#f.events do local event=f.events[index]
                if event.op:match('^component')then check(event.args[2]~=a.ownership.nativeToken,'retired audit cannot query its old component')end
            end
            check(f.backend:stop('remaining audit root'))
        end
        f.untilState('idle',2000);eq(a.mesh.materials[0],originalA);eq(b.mesh.materials[0],originalB)
        eq(f.backend:status().claims,0);eq(f.backend:status().quarantined,0);eq(f.count('materialCreateAndHold'),3)
    end
end)
test('more than32 sequential cleanly retired roots reuse capacity with unique cohort labels',function()
    for _,cooperative in ipairs({false,true})do
        local f=fixture(cooperative);f.active();local labels={};local generation=upvalue(f.backend.status,'g')
        local pool=upvalue(f.backend.status,'pool');local owners=upvalue(pool.newOwner,'owners')
        for index=1,36 do
            local root='clean-root-'..index;local record=f.record(1,root);local original=record.mesh.materials[0]
            check(f.backend:offer(record,0,'metal'));assigned(f,1)
            local group=generation.byRoot[root];check(group and group.state=='active');check(#generation.groups<=32)
            local cohort=group.manager.generation;local tierLabel=owners[group.owner].label
            check(not labels[cohort]and not labels[tierLabel],'cohort and owner labels must never repeat');labels[cohort]=true;labels[tierLabel]=true
            local retention=upvalue(group.adapter.abandonRetention,'retention');local retentionOwner=upvalue(retention.abandon,'owner')
            eq(owners[retentionOwner].label,cohort,'lease cohort and retention owner have exact new label')
            check(f.backend:retireRoot(root,'streamed out'));retired(f,group)
            eq(group.owner,nil);eq(group.cleanup,nil);eq(record.mesh.materials[0],original);eq(f.backend:status().claims,1)
        end
        local status=f.backend:status();eq(status.groups,1);eq(status.groupSerial,36);eq(status.groupCapSkips,0)
        eq(status.pendingRecords,0);eq(status.cursor,37);eq(f.count('materialCreateAndHold'),37)
        f.backend:stop();f.untilState('idle',1400);eq(f.backend:status().claims,0)
    end
end)
test('debt and active groups retain all32 simultaneous capacity slots',function()
    local f=fixture();f.active();local records={};local generation=upvalue(f.backend.status,'g')
    for index=1,32 do local record=f.record(1,'held-root-'..index);records[index]=record;check(f.backend:offer(record,0,'skin'))end
    assigned(f,32);local debt=generation.byRoot['held-root-1'];f.neutralFailed=true;check(f.backend:retireRoot('held-root-1','neutral debt'))
    for _=1,1800 do if debt.state=='debt'and not f.backend:status().logicalPhasePending then break end;f.step()end
    eq(debt.state,'debt');check(debt.owner~=nil);f.neutralFailed=false
    for index=33,34 do local record=f.record(1,'held-root-'..index);local original=record.mesh.materials[0];check(f.backend:offer(record,0,'metal'))
        local entry=generation.records[#generation.records]
        for _=1,80 do if entry.state=='skipped'then break end;f.step()end
        eq(entry.state,'skipped');eq(record.mesh.materials[0],original)
    end
    local status=f.backend:status();eq(status.groups,32);eq(status.groupSerial,32);eq(status.groupCapSkips,2);eq(status.rootCleanupDebt,1)
    eq(status.pendingRecords,0);eq(f.count('materialCreateAndHold'),33);eq(generation.groups[1],debt)
end)
test('retired records and root mappings cannot target a replacement cohort',function()
    for _,cooperative in ipairs({false,true})do
        local f=fixture(cooperative);f.active();local generation=upvalue(f.backend.status,'g')
        local old=f.record(1,'old-root');local original=old.mesh.materials[0];check(f.backend:offer(old,0,'gear'));assigned(f,1)
        local oldEntry=generation.records[1];local oldGroup=oldEntry.group;local oldOwner=oldGroup.owner
        check(f.backend:retireRoot('old-root','old retired'));retired(f,oldGroup)
        local current=f.record(1,'replacement-root');local currentOriginal=current.mesh.materials[0];check(f.backend:offer(current,0,'metal'));assigned(f,1)
        local replacement=generation.byRoot['replacement-root'];local encoder=current.mesh.materials[0]
        eq(generation.groups[1],replacement);check(replacement~=oldGroup and replacement.owner~=oldOwner)
        eq(oldEntry.group,oldGroup);eq(oldGroup.state,'retired');eq(generation.byRoot['old-root'],nil)
        check(oldGroup.manager.generation~=replacement.manager.generation);check(not f.backend:audit(old,0))
        check(f.backend:retireRoot('old-root','repeat old retirement'));check(not f.backend:offer(f.record(1,'old-root'),0,'skin'))
        for _=1,40 do f.step()end
        eq(replacement.state,'active');eq(current.mesh.materials[0],encoder);eq(old.mesh.materials[0],original);eq(f.count('materialCreateAndHold'),3)
        f.backend:stop();f.untilState('idle',1800);eq(current.mesh.materials[0],currentOriginal);eq(old.mesh.materials[0],original);eq(f.backend:status().claims,0)
    end
end)
test('failed root remains revoked after its cleaned capacity slot is reused',function()
    local f=fixture(true);f.customDepth=1;f.active();local generation=upvalue(f.backend.status,'g');local failed=f.record(1,'failed-root')
    check(f.backend:offer(failed,0,'gear'))
    for _=1,1800 do if generation.byRoot['failed-root']then break end;f.step()end
    local group=assert(generation.byRoot['failed-root']);retired(f,group);f.customDepth=3
    local replacement=f.record(1,'replacement-root');check(f.backend:offer(replacement,0,'metal'));assigned(f,1)
    eq(generation.groups[1],generation.byRoot['replacement-root']);eq(generation.byRoot['failed-root'],nil)
    check(not f.backend:offer(f.record(1,'failed-root'),0,'skin'),'capacity reuse cannot revive an assignment-failed root')
    eq(f.count('materialCreateAndHold'),3);f.backend:stop();f.untilState('idle',1800)
end)
test('first requested tier creates and configures only that root-specific encoder',function()
    for _,cooperative in ipairs({false,true})do for _,tier in ipairs({'metal','gear','clothing','skin'})do
        local f=fixture(cooperative);f.active();local r=f.record(1,'lazy-root');check(f.backend:offer(r,0,tier));assigned(f,1)
        eq(f.count('materialCreateAndHold'),2,'one compositor and only the requested tier')
        eq(f.count('materialConfigure'),2,'unused tiers never configure')
        local encoders=0
        for _,event in ipairs(f.events)do if event.op=='materialCreateAndHold'and event.args[3].kind=='encoder'then
            encoders=encoders+1;eq(event.args[3].tier,tier);eq(event.args[3].rootToken,'lazy-root')
        end end
        eq(encoders,1);eq(r.mesh.materials[0].name,tier);eq(f.backend:status().quarantined,0)
    end end
end)
test('later tier is created on demand and an already prepared tier is reused per root',function()
    for _,cooperative in ipairs({false,true})do
        local f=fixture(cooperative);f.active();local r=f.record(3,'lazy-root')
        check(f.backend:offer(r,0,'metal'));assigned(f,1);local metal=r.mesh.materials[0];eq(f.count('materialCreateAndHold'),2)
        check(f.backend:offer(r,1,'skin'));assigned(f,2);eq(f.count('materialCreateAndHold'),3);check(r.mesh.materials[1]~=metal)
        check(f.backend:offer(r,2,'metal'));assigned(f,3);eq(f.count('materialCreateAndHold'),3);eq(r.mesh.materials[2],metal)
        eq(f.count('materialConfigure'),3);eq(f.backend:status().claims,6)
        f.backend:stop();f.untilState('idle',2000);eq(f.backend:status().claims,0);eq(f.backend:status().quarantined,0)
    end
end)
test('root retirement releases a sparse high-tier claim and revokes future tier work',function()
    for _,cooperative in ipairs({false,true})do
        local f=fixture(cooperative);f.active();local r=f.record(1,'sparse-root');local original=r.mesh.materials[0]
        check(f.backend:offer(r,0,'metal'));assigned(f,1);local metal=r.mesh.materials[0]
        check(f.backend:retireRoot('sparse-root','sparse retirement'))
        for _=1,600 do f.step();if f.backend:status().claims==1 then break end end
        for _=1,20 do f.step()end -- finish the pure Lua group retirement after its final claim clears
        eq(f.backend:status().claims,1,'only compositor claim remains after exact sparse tier release')
        eq(f.backend:status().cells,1);eq(r.mesh.materials[0],original);eq(metal.vector[2],.5);eq(f.count('neutralizeEncoder'),1)
        check(not f.backend:offer(f.record(1,'sparse-root'),0,'skin'));eq(f.count('materialCreateAndHold'),2)
        f.backend:stop();f.untilState('idle',1200);eq(f.backend:status().claims,0)
    end
end)
test('generation stop restores and releases sparse nonadjacent tiers',function()
    for _,cooperative in ipairs({false,true})do
        local f=fixture(cooperative);f.active();local r=f.record(2,'sparse-root');local a,b=r.mesh.materials[0],r.mesh.materials[1]
        check(f.backend:offer(r,0,'clothing'));check(f.backend:offer(r,1,'metal'));assigned(f,2)
        eq(f.count('materialCreateAndHold'),3);check(f.backend:stop('sparse stop'));f.untilState('idle',1800)
        eq(r.mesh.materials[0],a);eq(r.mesh.materials[1],b);eq(f.count('neutralizeEncoder'),2)
        eq(f.backend:status().claims,0);eq(f.backend:status().cells,0);eq(f.backend:status().quarantined,0)
    end
end)
test('cancellation during a sparse tier constructor preserves exact claim cleanup',function()
    for _,cooperative in ipairs({false,true})do
        local f=fixture(cooperative);f.active();local r=f.record(1);local original=r.mesh.materials[0]
        f.createBefore=function(_,spec)eq(spec.tier,'metal');f.createBefore=nil;check(f.backend:stop('tier construction cancelled'))end
        check(f.backend:offer(r,0,'metal'));f.untilState('idle',1400)
        eq(f.count('materialCreateAndHold'),2);eq(f.materialWrites or 0,0);eq(r.mesh.materials[0],original)
        eq(f.count('neutralizeEncoder'),1);eq(f.backend:status().claims,0);eq(f.backend:status().quarantined,0)
    end
end)
test('unknown sparse tier construction remains quarantined without other tier creation or retry',function()
    for _,cooperative in ipairs({false,true})do
        local f=fixture(cooperative);f.active();local r=f.record(1);local original=r.mesh.materials[0];f.createThrow=true
        check(f.backend:offer(r,0,'metal'));f.untilState('debt',1400)
        eq(f.count('materialCreateAndHold'),2);eq(f.backend:status().quarantined,1);eq(r.mesh.materials[0],original);eq(f.materialWrites or 0,0)
        for _=1,20 do f.step()end;eq(f.count('materialCreateAndHold'),2);check(not f.backend:start(f.scope,3))
    end
end)
test('absent writer and diagnostic-shaped response cannot activate or write targets',function()
    local b=Backend.new();check(not b:start({epoch='x',targetProfile='x'},3));eq(b:status().state,'idle')
    local f=fixture();f.ready={ready=true,metadata_complete=true,strictMetadata=true,mutationAllowed=false}
    check(f.backend:start(f.scope,3));f.untilState('unavailable');eq(f.count('materialCreateAndHold'),0);eq(f.count('componentInvoke'),0)
end)
test('unsupported modes and forged material specification are rejected before creation',function()
    local f=fixture();for _,mode in ipairs({0,1,2,10,12,16})do check(not f.backend:start(f.scope,mode))end
    local p=Pool.new({trusted=true,snapshot=function()return f.proof end,createAndHold=function()error('must not call')end,
        capture=function()end,transact=function()end});local owner=p:newOwner('typed')
    for _,s in ipairs({{kind='encoder',tier='hair'},{kind='compositor',tier='skin'},{kind='encoder',tier='skin',address=42}})do
        local claim,ok=p:create(owner,s);check(not claim and not ok)
    end
end)
test('bounded compositor pre-constructor deferral releases only local reservation and retries without quarantine',function()
    local f=fixture(true,true);check(f.backend:start(f.scope,3));f.untilState('create')
    f.rpcReplies={materialCreateAndHold=table.pack({status='Deferred',index=2177,allocationAttempted=false})}
    for _=1,120 do f.step();if f.count('materialCreateAndHold')>=2 and not f.backend:status().logicalPhasePending then break end end
    eq(f.backend:status().state,'create');eq(f.backend:status().claims,0);eq(f.backend:status().cells,0);eq(f.backend:status().quarantined,0)
    check(not f.cells[2177],'server denial never reached a constructor or holder write')
    f.rpcReplies=nil;f.untilState('armed');eq(f.count('materialCreateAndHold'),3);check(f.backend:activate());f.untilState('active')
    f.backend:stop('deferred constructor cycle');f.untilState('idle',1500);eq(f.backend:status().claims,0)
end)

test('only exact admitted compositor deferral can remove its unexecuted local intent',function()
    for _,fault in ipairs({'attempted','created','ticket','wrongindex','wrongrole','scope'})do
        local f=fixture();local response={status='Deferred',index=2177,allocationAttempted=false}
        if fault=='attempted'then response.allocationAttempted=true elseif fault=='created'then response.created=true
        elseif fault=='ticket'then response.nativeTicket='ambiguous'elseif fault=='wrongindex'then response.index=2049 end
        local pool=Pool.new({trusted=true,snapshot=function()local p=copy(f.proof);p.current=f.current;return p end,capture=function()end,transact=function()end,
            createAndHold=function()if fault=='scope'then f.current=false end;return response end})
        local owner=pool:newOwner('defer-denial');local spec=fault=='wrongrole'and{kind='encoder',tier='skin'}or{kind='compositor'}
        local claim,held=pool:create(owner,spec);check(claim and not held,fault);eq(pool:stats().quarantined,1,'unknown or noncompositor outcome remains debt')
    end
end)

test('initial staging creates only compositor; root tiers use exact independent role ranges',function()
    local f=fixture();f.active();eq(f.count('materialCreateAndHold'),1);eq(f.count('materialCandidate'),0)
    local r=f.record(1);check(f.backend:offer(r,0,'skin'));for _=1,100 do f.step()end
    local indices={};for _,e in ipairs(f.events)do if e.op=='materialCreateAndHold'then indices[#indices+1]=e.args[2]end end
    eq(table.concat(indices,','),'2177,2049');eq(f.backend:status().claims,3)
end)
test('creation intent precedes reentrant abandon and no unknown constructor retry',function()
    local f=fixture();local pool,owner;local calls=0
    pool=Pool.new({trusted=true,snapshot=function()return f.proof end,capture=function()end,transact=function()end,
        createAndHold=function()
            calls=calls+1;eq(pool:stats().intent,1);eq(pool:stats().claims,1);check(pool:abandon(owner));error('unknown constructor')
        end})
    owner=pool:newOwner('creation');local claim,held=pool:create(owner,{kind='encoder',tier='skin'})
    check(claim and not held);eq(pool:stats().quarantined,1);pool:step();eq(pool:stats().claims,0)
    local another=pool:newOwner('later');check(not pool:create(another,{kind='encoder',tier='skin'}));eq(calls,1)
end)
test('applied then error construction quarantines cell and consumes only its failed claim',function()
    local f=fixture();f.createThrow=true;check(f.backend:start(f.scope,3));f.untilState('debt')
    local status=f.backend:status()
    eq(f.count('materialCreateAndHold'),1);eq(status.quarantined,1);check(status.bootstrapRetentionOnly)
    check(not f.backend:start(f.scope,4))
end)
test('active palette changes reuse the owned compositor and coalesce pending selections',function()
    local f=fixture()
    f.active()
    local generation=f.backend:status().generation
    local calls=f.count('camera')
    check(f.backend:selectMode(4) and f.backend:selectMode(14))
    check(not f.backend:selectMode(1))
    eq(f.backend:status().mode,3);check(f.backend:status().palettePending);eq(f.count('camera'),calls)
    f.step()
    eq(f.backend:status().mode,14);check(not f.backend:status().palettePending);eq(f.mode,14)
    eq(f.backend:status().generation,generation);eq(f.count('materialCreateAndHold'),1)
    eq(f.count('camera'),calls+1)
    f.backend:stop();f.untilState('idle')
    check(not f.row)
end)
test('creation readback failure is terminal, not an allocation retry loop',function()
    local f=fixture();f.createReadbackBad=true;check(f.backend:start(f.scope,3));f.untilState('debt')
    eq(f.count('materialCreateAndHold'),1);eq(f.backend:status().quarantined,1)
end)
test('two slots share one captured stencil triad and restore their exact original claims',function()
    local f=fixture();f.active();local r=f.record(2);local a,b=r.mesh.materials[0],r.mesh.materials[1]
    check(f.backend:offer(r,0,'skin'));check(f.backend:offer(r,1,'clothing'));check(not f.backend:offer(r,0,'skin'))
    for _=1,200 do f.step()end
    eq(f.materialWrites,2);eq(f.stencilWrites,3);eq(r.mesh.CustomDepthStencilValue,241);check(r.mesh.materials[0]~=a and r.mesh.materials[1]~=b)
    f.backend:stop('normal exit');f.untilState('idle')
    eq(r.mesh.materials[0],a);eq(r.mesh.materials[1],b);eq(r.mesh.bRenderCustomDepth,false)
    eq(r.mesh.CustomDepthStencilValue,18);eq(r.mesh.CustomDepthStencilWriteMask,4);eq(f.stencilWrites,6)
    eq(f.backend:status().claims,0);eq(f.backend:status().cells,0);check(not f.row)
end)
test('stop cancels queued assignment without setter and restores partially armed stencil',function()
    local f=fixture();f.active();local r=f.record(1);local old=r.mesh.materials[0];check(f.backend:offer(r,0,'gear'))
    for _=1,60 do f.step();if f.stencilWrites==1 then break end end
    eq(f.stencilWrites,1);f.backend:stop('cancel');f.untilState('idle')
    eq(f.materialWrites or 0,0);eq(r.mesh.materials[0],old);eq(r.mesh.CustomDepthStencilWriteMask,4)
end)
test('reentrant stop inside setter preserves write intent for restoration',function()
    local f=fixture();f.active();local r=f.record(1);local old=r.mesh.materials[0];check(f.backend:offer(r,0,'skin'))
    f.hook=function(op)if op=='componentReplaceMaterial'then f.hook=nil;f.backend:stop('callback cancel')end end
    f.untilState('idle');eq(r.mesh.materials[0],old);eq(r.mesh.CustomDepthStencilValue,18)
end)
test('context-loss abandon makes zero native calls and fresh scope drains only holder debt',function()
    local f=fixture();f.active();local r=f.record(1);check(f.backend:offer(r,0,'skin'));for _=1,100 do f.step()end
    local n=#f.events;f.backend:abandon('world lost');eq(#f.events,n);eq(f.backend:status().state,'abandoned')
    local before=f.count('componentRead')+f.count('componentInvoke')+f.count('componentCurrent')
    local fresh={epoch='world-2',targetProfile='injected'}
    for _=1,100 do if f.backend:status().state=='idle'then break end;f.backend:step(fresh,0)end
    eq(f.backend:status().state,'idle');eq(before,f.count('componentRead')+f.count('componentInvoke')+f.count('componentCurrent'))
end)
test('failed neutralization leaves compositor and original claims as explicit debt',function()
    local f=fixture();f.active();local r=f.record(1);check(f.backend:offer(r,0,'skin'));for _=1,100 do f.step()end
    f.neutralFailed=true;f.backend:stop();f.untilState('debt');check(f.row);check(f.backend:status().claims>=2)
end)
test('foreign outfit is preserved during restore and no source-key release is used',function()
    local f=fixture();f.active();local r=f.record(1);check(f.backend:offer(r,0,'skin'));for _=1,100 do f.step()end
    local foreign=f.object('foreign outfit');r.mesh.materials[0]=foreign;f.backend:stop();f.untilState('debt')
    eq(r.mesh.materials[0],foreign);eq(f.materialWrites,1)
end)
test('camera drift stops new assignments before any material setter',function()
    local f=fixture();f.active();local r=f.record(1);check(f.backend:offer(r,0,'skin'));f.cameraDrift=true
    f.step(.2);check(f.backend:status().state~='active');f.untilState('idle');eq(f.materialWrites or 0,0)
end)
test('one scheduler phase never performs two pool cell transactions',function()
    local f=fixture();f.active();local r=f.record(2);check(f.backend:offer(r,0,'skin'));check(f.backend:offer(r,1,'metal'))
    for _=1,200 do local n=f.count('holderTransact')+f.count('materialCreateAndHold');f.step();check(f.count('holderTransact')+f.count('materialCreateAndHold')-n<=1)end
    f.backend:stop();for _=1,300 do
        local n=f.count('holderTransact')+f.count('materialCreateAndHold');f.step();check(f.count('holderTransact')+f.count('materialCreateAndHold')-n<=1)
        if f.backend:status().state=='idle'then break end
    end
    eq(f.backend:status().state,'idle')
end)
test('audit cadence is bounded and caller allowance shares existing work budget',function()
    local f=fixture();f.active();f.step(0);local n=f.count('camera')
    for _=1,50 do f.step(0)end;eq(f.count('camera'),n)
    f.step(.1);eq(f.count('camera'),n+1)
    local ok,count=f.backend:tick(f.scope,.1,3);check(ok);eq(count,3)
    check(not f.backend:tick(f.scope,.1,17));check(not f.backend:step(f.scope,.09))
end)
test('new generation can start only after verified ordinary restoration and pool drain',function()
    local f=fixture();f.active();check(not f.backend:start(f.scope,4));f.backend:stop();f.untilState('idle')
    check(f.backend:start(f.scope,4));f.untilState('armed');check(f.backend:activate());f.untilState('active');eq(f.backend:status().generation,'thermal-2');eq(f.count('materialCreateAndHold'),2)
end)
test('production facade rejects unconditional generic material and stencil setters',function()
    local calls=0;local p=Native.new(function()calls=calls+1 end);check(p:setScope({epoch='x',targetProfile='x'}))
    local b=p:boundary('g')
    for _,name in ipairs({'SetMaterial','SetRenderCustomDepth','SetCustomDepthStencilValue','SetCustomDepthStencilWriteMask'})do
        check(not pcall(b.invoke,{},name,0,{}))
    end
    eq(calls,0)
end)
test('same-call source compare rejects a foreign outfit arriving after earlier reads',function()
    local f=fixture();f.active();local r=f.record(1);check(f.backend:offer(r,0,'skin'));local foreign=f.object('late outfit')
    local fired=false
    f.hook=function(op)if op=='componentReplaceMaterial'then f.hook=nil;r.mesh.materials[0]=foreign;fired=true end end
    for _=1,100 do f.step();if fired then break end end
    check(fired);eq(f.materialWrites or 0,0);eq(r.mesh.materials[0],foreign)
    f.backend:stop();f.untilState('debt');eq(r.mesh.materials[0],foreign);eq(f.materialWrites or 0,0)
end)
test('same-call original-cell renewal rejects late recycled retention without writing slot',function()
    local f=fixture();f.active();local r=f.record(1);local original=r.mesh.materials[0];check(f.backend:offer(r,0,'skin'))
    local fired=false
    f.hook=function(op,_,_,_,_,_,_,binding)
        if op=='componentReplaceMaterial'then f.hook=nil;f.cells[binding.index]=f.object('foreign cell');fired=true end
    end
    for _=1,100 do f.step();if fired then break end end
    check(fired);eq(f.materialWrites or 0,0);eq(r.mesh.materials[0],original)
end)
test('null slot uses exact null acquisition and restores nullptr without a fake cell',function()
    local f=fixture();f.active();local r=f.record(1);r.mesh.materials[0]=nil;check(f.backend:offer(r,0,'metal'))
    for _=1,100 do f.step()end;check(r.mesh.materials[0]~=nil);eq(f.backend:status().claims,2)
    f.backend:stop();f.untilState('idle');eq(r.mesh.materials[0],nil)
end)
test('implicit epoch change abandons before any stale native access',function()
    local f=fixture();f.active();local n=#f.events
    check(not f.backend:step({epoch='world-2',targetProfile='injected'},0));eq(#f.events,n);eq(f.backend:status().state,'abandoned')
end)
test('budgeted tick cannot exceed cooperative deadline or hard phase allowance',function()
    local f=fixture();check(f.backend:start(f.scope,3));local t=0
    local b=Backend.new(f.dispatch,{clock=function()t=t+.0006;return t end});check(b:start(f.scope,3))
    local _,n=b:tick(f.scope,0,16);eq(n,1);eq(b:status().state,'create')
end)
test('malformed created descriptors or holder proofs never escape as retained encoders',function()
    for _,mutate in ipairs({
        function(r)r.index=r.index+1 end,function(r)r.proof.rootLease='foreign-root'end,
        function(r)r.after.identity.serial=0 end,function(r)r.created=false end,
        function(r)r.before=copy(r.after)end,function(r)r.object=nil end})do
        local f=fixture();f.createResultHook=mutate;check(f.backend:start(f.scope,3));f.untilState('debt')
        eq(f.count('materialCreateAndHold'),1);eq(f.count('camera'),0);eq(f.backend:status().quarantined,1)
    end
end)
test('abandon from inside coarse construction keeps unknown cell quarantined without stale callbacks',function()
    local f=fixture();local n
    f.createBefore=function()f.createBefore=nil;f.backend:abandon('constructor callback');n=#f.events end
    check(f.backend:start(f.scope,3));f.step();f.step()
    eq(f.backend:status().state,'abandoned');eq(f.count('materialCreateAndHold'),1);eq(#f.events,n)
    eq(f.backend:status().quarantined,1)
end)
test('reentrant scheduler call revokes current work without resetting phase budgets',function()
    local f=fixture();f.active();local r=f.record(1);check(f.backend:offer(r,0,'skin'))
    f.hook=function(op)if op=='componentReplaceMaterial'then f.hook=nil;check(not f.backend:step(f.scope,0))end end
    f.untilState('idle');eq(r.mesh.CustomDepthStencilValue,18)
end)
test('prepared assets never attach or enable a camera until explicit backend-retirement barrier',function()
    local f=fixture();check(f.backend:start(f.scope,3));f.untilState('armed')
    for _=1,30 do f.step()end;eq(f.count('camera'),0);check(not f.row);check(not f.backend:status().active)
    check(f.backend:activate());f.untilState('active');check(f.row)
end)
test('native acquisition ticket blocks stale clear on same index and identical material reuse',function()
    local f=fixture();f.active();local r=f.record(1);check(f.backend:offer(r,0,'skin'));for _=1,100 do f.step()end
    local p=Native.new(f.dispatch);check(p:setScope(f.scope))
    local index=2049;local object=f.cells[index];local descriptor=f.desc(object);local old=f.cellTickets[index]
    f.ticketSerial=f.ticketSerial+1;f.cellTickets[index]='native-acquire-'..f.ticketSerial
    local r=p.pool.transact(f.proof,index,'clear',descriptor,nil,old)
    check(r and not r.matched and not r.writeAttempted);eq(f.cells[index],object)
    local calls=#f.events;check(not p.pool.transact(f.proof,index,'clear',descriptor,nil,nil));eq(#f.events,calls)
end)
test('two roots receive distinct private tier MIDs and one poisoned root cannot recolor the other',function()
    local f=fixture();f.active();local a,b=f.record(2,'root-A'),f.record(1,'root-B')
    local oldA=a.mesh.materials[0];check(f.backend:offer(a,0,'skin'));check(f.backend:offer(b,0,'skin'))
    for _=1,250 do f.step()end
    local midA,midB=a.mesh.materials[0],b.mesh.materials[0];check(midA~=midB);eq(midA.rootToken,'root-A');eq(midB.rootToken,'root-B')
    eq(midA.vector[2],.0625);eq(midB.vector[2],.0625);eq(f.count('materialCreateAndHold'),3)
    f.invalidRoot='root-A';check(f.backend:offer(a,1,'clothing'))
    for _=1,160 do f.step()end
    eq(a.mesh.materials[0],oldA);eq(midA.vector[2],.5);eq(midB.vector[2],.0625)
    eq(b.mesh.materials[0],midB);check(f.backend:status().active);check(f.cameraActive)
    f.backend:stop();f.untilState('idle',1000)
end)
test('aggregate 128 root-tier cap leaves excess roots untouched without revoking prepared roots',function()
    local f=fixture();f.active();local rows={}
    for i=1,33 do local r=f.record(4,'root-'..i);rows[i]={r=r,old=r.mesh.materials[0]}
        for index,tier in ipairs({'skin','clothing','gear','metal'})do check(f.backend:offer(r,index-1,tier))end
    end
    for _=1,3500 do f.step()end
    eq(f.backend:status().groups,32);eq(f.count('materialCreateAndHold'),129);eq(rows[33].r.mesh.materials[0],rows[33].old)
    check(rows[1].r.mesh.materials[0]~=rows[1].old);check(f.backend:status().active)
end)
test('existing slot audit captures changed outfit without new MID or second discovery scan',function()
    local f=fixture();f.active();local r=f.record(1);check(f.backend:offer(r,0,'clothing'));for _=1,120 do f.step()end
    local encoder=r.mesh.materials[0];local latest=f.object('new outfit');r.mesh.materials[0]=latest
    check(f.backend:audit(r,0));for _=1,100 do f.step()end
    eq(r.mesh.materials[0],encoder);eq(f.count('materialCreateAndHold'),2)
    f.backend:stop();f.untilState('idle');eq(r.mesh.materials[0],latest)
end)

test('unchanged owned-slot audits verify the original ticket and current encoder without replaying a setter',function()
    local f=fixture(true);f.active();local r=f.record(1);local original=r.mesh.materials[0]
    check(f.backend:offer(r,0,'skin'));assigned(f,1)
    local encoder=r.mesh.materials[0];local writes=f.count('componentReplaceMaterial')
    local verifications=f.count('holderTransact');local reads=f.count('componentInvoke')
    -- Service::beginSlotLease rejects another ordinary write to an owned
    -- lease before Provider dispatch. A successful audit must avoid that RPC.
    f.rpcReplies={componentReplaceMaterial=table.pack(nil,'operation:status=0;host=0')}
    for _=1,3 do check(f.backend:audit(r,0));assigned(f,1)end
    eq(f.count('componentReplaceMaterial'),writes);eq(f.materialWrites,1)
    check(f.count('holderTransact')>=verifications+3);check(f.count('componentInvoke')>=reads+9)
    eq(f.backend:status().rootRetirements,0);eq(r.mesh.materials[0],encoder)
    f.rpcReplies=nil;check(f.backend:stop('owned audit cleanup'));f.untilState('idle',1800)
    eq(r.mesh.materials[0],original);eq(f.materialWrites,2);eq(f.backend:status().claims,0)
end)
test('uncaptured streaming candidate spends one bounded native capture phase before group work',function()
    local f=fixture();f.active();local r=f.record(1);local token=r.ownership.nativeToken;r.ownership.nativeToken=nil
    f.hook=function(op)if op=='componentCapture'then f.hook=nil;r.ownership.nativeToken=token end end
    check(f.backend:offer(r,0,'skin'));for _=1,120 do f.step()end
    eq(f.count('componentCapture'),1);check(r.mesh.materials[0].kind=='encoder')
end)
test('configuration retains MID across bounded pending steps and blocks replay or unverified assignment',function()
    local f=fixture();f.configReply={status='Pending',step=1};check(f.backend:start(f.scope,3))
    f.step();f.step();f.step();eq(f.backend:status().state,'configurePP');eq(f.backend:status().claims,1);eq(f.count('camera'),0)
    f.configReply={status='Verified',step=2};f.untilState('armed');check(f.backend:activate());f.untilState('active')
    local r=f.record(1);check(f.backend:offer(r,0,'skin'));f.configReply={status='Pending',step=1}
    for _=1,70 do f.step()end;eq(f.materialWrites or 0,0);check(f.backend:status().active)
    eq(f.count('materialCreateAndHold'),2) -- one PP, one quarantined root preparation; never constructor retry
end)
test('native bootstrap uses monotonic bounded Pending steps and never restarts creation',function()
    local f=fixture();f.beginReply={contract=Native.CONTRACT,status='Pending',step=1};check(f.backend:start(f.scope,3))
    f.step();eq(f.count('generationBegin'),1);eq(f.count('materialCreateAndHold'),0);eq(f.backend:status().bootstrapProgress,1)
    f.beginReply.step=69;f.step();eq(f.count('generationBegin'),2);eq(f.backend:status().bootstrapProgress,69)
    f.beginReply.step=256;f.step();eq(f.count('generationBegin'),3);eq(f.backend:status().state,'begin')
    f.beginReply=nil;f.untilState('armed');eq(f.count('generationBegin'),4);eq(f.count('materialCreateAndHold'),1)
end)
test('equal zero and later Pending resource deferrals wait without readiness then complete once',function()
    for _,cooperative in ipairs({false,true})do
        local f=fixture(cooperative);check(f.backend:start(f.scope,3))
        for index,step in ipairs({0,0,1,1,1,2,2,256,256})do
            f.beginReply={contract=Native.CONTRACT,status='Pending',step=step};f.step()
            local status=f.backend:status()
            eq(status.state,'begin');eq(status.bootstrapProgress,step);eq(status.active,false)
            eq(status.claims,0);eq(status.cells,0);eq(f.count('generationBegin'),index)
            eq(f.count('materialCreateAndHold'),0);eq(f.count('camera'),0)
            eq(f.count('holderTransact'),0);eq(f.count('componentFields'),0)
            check(not f.backend:activate(),'Pending must not cross activation barrier')
        end
        f.beginReply=nil;f.untilState('armed');eq(f.count('generationBegin'),10)
        eq(f.count('materialCreateAndHold'),1);eq(f.count('camera'),0)
        check(f.backend:activate());f.untilState('active');eq(f.count('materialCreateAndHold'),1)
        check(f.backend:stop('complete after deferred bootstrap'));f.untilState('idle')
        eq(f.count('generationEnd'),1);eq(f.backend:status().claims,0)
    end
end)
test('backward malformed or out-of-bound bootstrap progress grants no owner or creation',function()
    for _,invalid in ipairs({{contract=Native.CONTRACT,status='Pending',step=-1},{contract=Native.CONTRACT,status='Pending',step=257},
        {contract=Native.CONTRACT,status='Pending',step=1.5},{contract='diagnostic',status='Pending',step=2}})do
        local f=fixture();f.beginReply=invalid;check(f.backend:start(f.scope,3));f.step();eq(f.backend:status().state,'unavailable');eq(f.count('materialCreateAndHold'),0)
    end
    for _,backward in ipairs({0,1})do
        local f=fixture();f.beginReply={contract=Native.CONTRACT,status='Pending',step=2};check(f.backend:start(f.scope,3));f.step()
        f.beginReply.step=backward;f.step()
        eq(f.backend:status().state,'unavailable');eq(f.count('generationBegin'),2);eq(f.count('materialCreateAndHold'),0)
        eq(f.backend:status().claims,0);eq(f.count('camera'),0)
    end
end)
test('cancellation during Pending cannot resume or duplicate native begin',function()
    local f=fixture();f.beginReply={contract=Native.CONTRACT,status='Pending',step=1};check(f.backend:start(f.scope,3));f.step()
    local calls=#f.events;check(f.backend:stop('cancel bootstrap'));eq(#f.events,calls)
    f.untilState('idle');eq(f.count('generationBegin'),1);eq(f.count('materialCreateAndHold'),0);eq(f.count('generationEnd'),1)
end)
test('read-only discovery root alias retires the exact native-captured root group',function()
    local f=fixture();f.active();local r=f.record(1,'lua-root');r.ownership.nativeToken=nil
    f.hook=function(op)
        if op=='componentCapture'then
            f.hook=nil;r.ownership.nativeToken='component-'..r.mesh.address
            local p=f.proofs[r.ownership.nativeToken];p.root='native-root';p.rootToken='r-native'
        end
    end
    check(f.backend:offer(r,0,'skin'));for _=1,140 do f.step()end
    -- The original source proof still names its read-only discovery generation.
    check(f.backend:retireRoot('lua-root','discovery root retired'))
    for _=1,140 do f.step()end
    check(f.backend:status().active)
end)
test('cooperative real Pool create spans three original-state RPC ticks with fresh scope and no quarantine',function()
    local f=fixture(true);check(f.backend:start(f.scope,3));f.step();eq(f.count('generationBegin'),1)
    for i,op in ipairs({'holderSnapshot','materialCreateAndHold','holderSnapshot'})do
        local fresh={epoch=f.scope.epoch,targetProfile=f.scope.targetProfile,publication=i}
        f.step(0,fresh);eq(f.events[#f.events].op,op);eq(f.lastScope,fresh)
        if i<3 then check(f.backend:status().logicalPhasePending)end
    end
    eq(f.backend:status().state,'configurePP');eq(f.backend:status().quarantined,0);eq(f.count('materialCreateAndHold'),1)
    check(not f.backend:status().logicalPhasePending);f.untilState('armed')
end)
test('cooperative real multi-query adapter assigns two slots and restores one shared stencil triad',function()
    local f=fixture(true);f.active();local r=f.record(2);local a,b=r.mesh.materials[0],r.mesh.materials[1]
    check(f.backend:offer(r,0,'skin'));check(f.backend:offer(r,1,'clothing'))
    for _=1,1800 do f.step();if f.materialWrites==2 then break end end
    eq(f.materialWrites,2);eq(f.stencilWrites,3);eq(f.count('materialCreateAndHold'),3)
    local sources,capabilities=0,0
    for _,event in ipairs(f.events)do if event.op=='componentInvoke'then
        if event.args[3]=='GetMaterial'then sources=sources+1
        elseif event.args[3]=='GetConsoleVariableIntValue'then capabilities=capabilities+1 end
    end end
    check(sources>=5 and capabilities==2,'actual native source reads and CustomDepth capability checks must execute')
    check(f.backend:stop('normal'));f.untilState('idle',2000)
    eq(r.mesh.materials[0],a);eq(r.mesh.materials[1],b);eq(r.mesh.bRenderCustomDepth,false)
    eq(r.mesh.CustomDepthStencilValue,18);eq(r.mesh.CustomDepthStencilWriteMask,4);eq(f.stencilWrites,6)
    eq(f.backend:status().claims,0);eq(f.backend:status().quarantined,0)
end)
test('cooperative stop before or after constructor finishes exact acquisition once then cleans and permits reuse',function()
    for _,when in ipairs({'before','after','callback'})do
        local f=fixture(true);check(f.backend:start(f.scope,3));f.step();f.step()
        eq(f.backend:status().pendingOperation,'materialCreateAndHold')
        if when=='before'then check(f.backend:stop('before constructor'))
        elseif when=='callback'then f.createBefore=function()f.createBefore=nil;check(f.backend:stop('constructor callback'))end end
        if when~='before'then f.step();if when=='after'then check(f.backend:stop('after constructor'))end end
        f.untilState('idle',1000);eq(f.count('materialCreateAndHold'),1);eq(f.materialWrites or 0,0)
        eq(f.backend:status().claims,0);eq(f.backend:status().quarantined,0)
        check(f.backend:start(f.scope,4));f.untilState('armed');eq(f.count('materialCreateAndHold'),2)
    end
end)
test('cooperative cancellation before the next ordinary setter restores without new NPC assignment',function()
    local f=fixture(true);f.active();local r=f.record(1);local original=r.mesh.materials[0]
    check(f.backend:offer(r,0,'skin'))
    local function atSetter()
        local entry=upvalue(f.backend.offer,'g').records[1]
        local slot=entry and entry.lease and entry.lease.slots[0]
        return slot and slot.pending and slot.pending.stage=='setMaterial'
    end
    for _=1,1400 do if atSetter()then break end;f.step()end
    check(atSetter());eq(f.materialWrites or 0,0)
    f.backend:stop('before yielded setter');f.untilState('idle',1800)
    eq(f.materialWrites or 0,0);eq(r.mesh.materials[0],original);eq(r.mesh.CustomDepthStencilValue,18)
    eq(f.backend:status().quarantined,0)
end)
test('cooperative stop during original hold finishes its exact claim before cleanup without double release',function()
    local f=fixture(true);f.active();local r=f.record(1);local original=r.mesh.materials[0]
    check(f.backend:offer(r,0,'skin'))
    for _=1,1400 do if f.backend:status().pendingOperation=='holderTransact'then break end;f.step()end
    eq(f.backend:status().pendingOperation,'holderTransact');eq(f.count('holderTransact'),0)
    f.backend:stop('original hold yielded');f.untilState('idle',1800)
    eq(r.mesh.materials[0],original);eq(f.materialWrites or 0,0);eq(f.backend:status().claims,0)
    eq(f.backend:status().quarantined,0)
    local holds=0
    for _,event in ipairs(f.events)do if event.op=='holderTransact'and event.args[3]=='hold'then holds=holds+1 end end
    eq(holds,1,'the exact pending original acquisition is completed once, not suppressed or retried')
end)
test('cooperative public audits and root retirement cannot mutate an outstanding logical phase',function()
    local f=fixture(true);f.active();local r=f.record(1,'root-A');check(f.backend:offer(r,0,'skin'))
    for _=1,50 do f.step();if f.count('materialCreateAndHold')==2 then break end end
    check(f.backend:status().logicalPhasePending);check(not f.backend:retireRoot('root-A'));check(not f.backend:audit(r,0))
    while f.backend:status().logicalPhasePending do f.step()end
    check(f.backend:retireRoot('root-A'));f.backend:stop();f.untilState('idle',1200)
end)
test('cooperative root retirement cancels queued work before capture or before group creation by either exact alias',function()
    for _,when in ipairs({'beforeCapture','sourceAlias','nativeAlias'})do
        local f=fixture(true);f.active();local r=f.record(1,'source-root');local original=r.mesh.materials[0]
        r.ownership.nativeToken=nil
        f.hook=function(op)if op=='componentCapture'then
            f.hook=nil;r.ownership.nativeToken='component-'..r.mesh.address;r.ownership.root='native-root'
        end end
        check(f.backend:offer(r,0,'skin'))
        if when~='beforeCapture'then
            for _=1,30 do if f.count('componentCapture')==1 then break end;f.step()end
            eq(f.count('componentCapture'),1);eq(f.backend:status().groups,0)
        end
        check(f.backend:retireRoot(when=='nativeAlias'and'native-root'or'source-root'))
        for _=1,50 do f.step()end
        eq(f.count('materialCreateAndHold'),1);eq(r.mesh.materials[0],original);eq(f.materialWrites or 0,0)
        if when=='beforeCapture'then eq(f.count('componentCapture'),0)end
        check(not f.backend:offer(f.record(1,'source-root'),0,'gear'),'a retired source generation cannot accept new slots')
    end
end)
test('cooperative hard abandon or changed scope discards pending continuation with no stale native callbacks',function()
    for _,kind in ipairs({'hard','scope'})do
        local f=fixture(true);check(f.backend:start(f.scope,3));f.step();f.step()
        if kind=='hard'then f.step();eq(f.count('materialCreateAndHold'),1)end
        local n=#f.events
        if kind=='hard'then f.backend:abandon('owner lost')
        else f.step(0,{epoch='new-world',targetProfile=f.scope.targetProfile})end
        eq(#f.events,n);eq(f.backend:status().state,'abandoned');check(not f.backend:status().logicalPhasePending)
        for _=1,4 do f.step()end;eq(#f.events,n);check(not f.backend:start(f.scope,3))
    end
end)
test('cooperative unknown create outcome never retries output or constructor and retains explicit quarantine',function()
    local f=fixture(true);f.createThrow=true;check(f.backend:start(f.scope,3));f.untilState('debt',500)
    eq(f.count('materialCreateAndHold'),1);eq(f.backend:status().quarantined,1)
    local n=#f.events;for _=1,10 do f.step()end;eq(#f.events,n);check(not f.backend:start(f.scope,3))
end)
test('cooperative logical resume cap latches debt instead of resuming a possibly held native acquisition',function()
    local f=fixture(true);check(f.backend:start(f.scope,3));f.step()
    local cap=Backend.MAX_PHASE_RESUMES;Backend.MAX_PHASE_RESUMES=2
    f.step();f.step();Backend.MAX_PHASE_RESUMES=cap
    eq(f.backend:status().state,'debt');eq(f.count('materialCreateAndHold'),1)
    local n=#f.events;for _=1,3 do f.step()end;eq(#f.events,n)
end)
test('cooperative tick allowance cannot batch multiple RPCs and pre-Begin cancellation remains pure Lua',function()
    local f=fixture(true);check(f.backend:start(f.scope,3));local n=#f.events
    f.backend:tick(f.scope,0,16);eq(#f.events-n,1)
    local a=fixture(true);check(a.backend:start(a.scope,3));a.backend:stop('queued only')
    eq(#a.events,0);eq(a.backend:status().state,'idle');check(a.backend:status().emptyGeneration)
end)
local function pendingComponentRead(f)
    f.active();local record=f.record(1);check(f.backend:offer(record,0,'skin'))
    for _=1,1400 do
        local entry=upvalue(f.backend.offer,'g').records[1]
        local job=entry and entry.lease and entry.lease.queue[1]
        if job and job.stage=='capture'and entry.lease.captureIndex==1 then return record end
        f.step()
    end
    error('componentRead stage never reached')
end
test('cooperative Budget and other native read failures fail closed without blind retries',function()
    for _,host in ipairs({10,11,12})do
        local f=fixture(true);pendingComponentRead(f)
        f.readReply=function()return false,'view:status=5;host='..host end
        f.step();eq(f.count('componentRead'),1)
        for _=1,120 do f.step()end
        eq(f.count('componentRead'),1);eq(f.materialWrites or 0,0);eq(f.stencilWrites or 0,0)
        eq(f.backend:status().rootRetirements,1)
    end
end)

test('backend status bounds root failure text and retirement count without changing generation reason',function()
    local f=fixture(true);pendingComponentRead(f)
    for _=1,1500 do if f.backend:status().assignedSlots==1 and not f.backend:status().logicalPhasePending then break end;f.step()end
    eq(f.backend:status().assignedSlots,1);local reason=f.backend:status().reason
    check(f.backend:retireRoot('npc-root','bad\n\0<>/'..string.rep('x',120)));local status=f.backend:status()
    eq(status.rootRetirements,1);eq(status.reason,reason);eq(#status.lastRootFailure,96)
    check(not status.lastRootFailure:find('[^A-Za-z0-9 _:%-;=%.]'),'untrusted retirement reason escaped whitelist')
    check(f.backend:retireRoot('npc-root','repeat'));eq(f.backend:status().rootRetirements,1)
end)
test('CustomDepth1 refusal retains exact capability reason without target writes or repeated retirement',function()
    local f=fixture(true);f.customDepth=1;f.active();check(f.backend:offer(f.record(1),0,'skin'))
    for _=1,1400 do if f.backend:status().rootRetirements>0 then break end;f.step()end
    local status=f.backend:status();eq(status.rootRetirements,1);eq(status.lastRootFailure,'custom depth3 required');eq(status.assignedSlots,0)
    eq(f.materialWrites or 0,0);eq(f.stencilWrites or 0,0);local creates=f.count('materialCreateAndHold');eq(creates,2)
    for _=1,200 do f.step()end
    eq(f.backend:status().rootRetirements,1);eq(f.backend:status().lastRootFailure,'custom depth3 required')
    eq(f.count('materialCreateAndHold'),creates);eq(f.materialWrites or 0,0);eq(f.stencilWrites or 0,0)
end)
local function fieldAssigned(f,count)
    for _=1,2400 do
        if f.backend:status().assignedSlots==count and not f.backend:status().logicalPhasePending then return end
        f.step()
    end
    error('did not mark '..count..' components: '..f.backend:status().state)
end
local function noNpcMaterialCalls(f,first)
    for index=first or 1,#f.events do local e=f.events[index]
        check(e.op~='componentReplaceMaterial'and e.op~='materialCandidate'and e.op~='identityCandidate'and e.op~='neutralizeEncoder','field route entered NPC material operation '..e.op)
        if e.op=='componentInvoke'then check(e.args[3]=='GetConsoleVariableIntValue','field route invoked '..tostring(e.args[3]))end
        if e.op=='materialCreateAndHold'then eq(e.args[3].kind,'compositor','no NPC MID constructors')end
        if e.op=='holderTransact'and e.args[3]=='hold'then error('field route acquired an NPC material hold')end
    end
end
local function skippedFieldCapture(label,tier)
    local f=fixture(true,true);f.active();local native=f.record(1,label..'-native')
    local record={mesh=native.mesh,ownership={identity=native.ownership.identity,owner=native.ownership.owner,root=label..'-discovery',path={}}}
    f.rpcReplies={componentCapture=table.pack(nil,'component_capture:status=11;host=0')}
    check(f.backend:offerComponent(record,tier or'clothing'))
    local generation=upvalue(f.backend.status,'g');local entry=generation.records[1]
    local function skipped()
        for _=1,40 do if entry.state=='skipped'and not f.backend:status().logicalPhasePending then return end;f.step()end
        error('capture did not finish skipped')
    end
    skipped();eq(f.count('componentCapture'),1);eq(entry.group,nil);eq(entry.lease,nil);eq(f.stencilWrites or 0,0)
    return f,record,entry,generation,skipped
end

test('failed prelease field capture recovers through one backed-off same-discovery audit for every tag',function()
    for index,tier in ipairs({'skin','clothing','gear','metal'})do
        local f,r,entry,generation=skippedFieldCapture('retry-'..tier,tier)
        for _=1,20 do check(not f.backend:auditComponent(r,tier))end
        eq(f.count('componentCapture'),1);f.rpcReplies=nil;f.step(Backend.CAPTURE_RETRY_SECONDS)
        check(f.backend:auditComponent(r,tier));check(not f.backend:auditComponent(r,tier),'one queued retry only')
        fieldAssigned(f,1);eq(f.count('componentCapture'),2);eq(entry.captureAttempts,2)
        eq(#generation.records,1);eq(generation.byAddress[r.ownership.identity.address][0],entry)
        eq(r.mesh.CustomDepthStencilValue,240+index);eq(r.mesh.bRenderCustomDepth,true);eq(r.mesh.CustomDepthStencilWriteMask,7)
        eq(f.count('componentFields'),1);eq(f.count('componentCurrent'),0,'captured bookkeeping needs no duplicate current query; arm re-proves authority')
        check(f.backend:stop('recovered component off'));f.untilState('idle',240)
        eq(r.mesh.CustomDepthStencilValue,18);eq(r.mesh.bRenderCustomDepth,false);eq(r.mesh.CustomDepthStencilWriteMask,4);noNpcMaterialCalls(f)
    end
end)

test('failed capture can queue its inert retry while an unrelated component pipeline remains pending',function()
    local f,r,entry,generation=skippedFieldCapture('busy-retry');f.rpcReplies=nil
    for index=1,24 do local native=f.record(1,'busy-current-'..index)
        check(f.backend:offerComponent({mesh=native.mesh,ownership={identity=native.ownership.identity,owner=native.ownership.owner,
            root='busy-discovery-'..index,path={}}},'clothing'))end
    f.step(Backend.CAPTURE_RETRY_SECONDS);check(f.backend:status().logicalPhasePending,'unrelated real cooperative request is outstanding')
    local calls=#f.events;check(f.backend:auditComponent(r,'clothing'));check(not f.backend:auditComponent(r,'clothing'))
    eq(#f.events,calls,'retry enqueue is pure bookkeeping, not an extra native call')
    fieldAssigned(f,25);eq(entry.state,'active');eq(entry.captureAttempts,2);eq(#generation.records,25);eq(f.count('componentCapture'),26)
    f.backend:stop('queued retry exit');f.untilState('idle',2000);noNpcMaterialCalls(f)
end)

test('prelease capture retry has a total attempt cap and cannot flood records or native phases',function()
    local f,r,entry,generation,skipped=skippedFieldCapture('bounded-retry')
    for attempt=2,Backend.MAX_CAPTURE_ATTEMPTS do
        f.step((attempt-1)*Backend.CAPTURE_RETRY_SECONDS)
        check(f.backend:auditComponent(r,'clothing'));local calls=#f.events
        for _=1,50 do check(not f.backend:auditComponent(r,'clothing'))end
        eq(#f.events,calls,'public retry enqueue is pure Lua');skipped();eq(f.count('componentCapture'),attempt)
    end
    f.step(100);for _=1,50 do check(not f.backend:auditComponent(r,'clothing'));f.step()end
    eq(entry.captureAttempts,Backend.MAX_CAPTURE_ATTEMPTS);eq(f.count('componentCapture'),Backend.MAX_CAPTURE_ATTEMPTS)
    eq(#generation.records,1);eq(#generation.groups,0);eq(f.count('componentFields'),0);eq(f.stencilWrites or 0,0)
    check(f.backend:stop('exhausted capture off'));f.untilState('idle',120);noNpcMaterialCalls(f)
end)

test('prelease retries reject changed discovery identities and retired root or component work',function()
    for _,changed in ipairs({'mesh','root','componentSerial','ownerSerial'})do
        local f,r=skippedFieldCapture('changed-'..changed);f.step(2)
        local alias={mesh=r.mesh,ownership={root=r.ownership.root,identity={},owner={}}}
        for key,value in pairs(r.ownership.identity)do alias.ownership.identity[key]=value end
        for key,value in pairs(r.ownership.owner)do alias.ownership.owner[key]=value end
        if changed=='mesh'then alias.mesh=f.object('other mesh')elseif changed=='root'then alias.ownership.root='other root'
        elseif changed=='componentSerial'then alias.ownership.identity.serial=alias.ownership.identity.serial+1
        else alias.ownership.owner.serial=alias.ownership.owner.serial+1 end
        local calls=#f.events;check(not f.backend:auditComponent(alias,'skin'));eq(#f.events,calls)
    end
    for _,when in ipairs({'before','queued','component'})do
        local f,r=skippedFieldCapture('retired-'..when);f.step(2)
        if when=='queued'then check(f.backend:auditComponent(r,'skin'))end
        if when=='component'then check(f.backend:retireComponent(r,'component left'))else check(f.backend:retireRoot(r.ownership.root,'root left'))end
        check(not f.backend:auditComponent(r,'skin'));f.rpcReplies=nil
        for _=1,40 do f.step()end
        eq(f.count('componentCapture'),1);eq(f.count('componentFields'),0);eq(f.stencilWrites or 0,0)
    end
end)

test('cancellation during a prelease recapture prevents group admission and ordinary field writes',function()
    local f,r,entry,generation=skippedFieldCapture('cancel-retry');f.rpcReplies=nil;f.step(2)
    check(f.backend:auditComponent(r,'skin'))
    f.hook=function(op)if op=='componentCapture'then f.hook=nil;check(f.backend:stop('retry capture cancelled'))end end
    f.untilState('idle',240);eq(f.count('componentCapture'),2);eq(#generation.groups,0);eq(entry.lease,nil)
    eq(f.count('componentFields'),0);eq(f.stencilWrites or 0,0);noNpcMaterialCalls(f)
end)

test('uncertain field arm with a lease never becomes a prelease capture retry',function()
    local f=fixture(true,true);f.active();local r=f.record(1,'leased-no-recapture')
    f.rpcReplies={componentFields=table.pack({ok=false,reason='outcome uncertain',owned=7})}
    check(f.backend:offerComponent(r,'skin'));local generation=upvalue(f.backend.status,'g');local entry=generation.records[1]
    for _=1,60 do f.step()end
    check(entry.lease and entry.componentDebt);f.step(100)
    local captures=f.count('componentCapture');local fields=f.count('componentFields')
    for _=1,30 do check(not f.backend:auditComponent(r,'skin'));f.step()end
    eq(f.count('componentCapture'),captures);eq(f.count('componentFields'),fields);check(not entry.closed)
    eq(f.backend:status().componentCleanupDebt,1);noNpcMaterialCalls(f)
end)

test('component field route marks all four tiers once without NPC material access or holds',function()
    local f=fixture(true,true);f.active();local records={};local original={}
    for index,tier in ipairs({'skin','clothing','gear','metal'})do
        local r=f.record(7,'field-root-'..index);records[index]=r;original[index]=r.mesh.materials[0]
        check(f.backend:offerComponent(r,tier));check(not f.backend:offer(r,6,tier),'second slot must not become another field job')
    end
    fieldAssigned(f,4)
    for index,r in ipairs(records)do eq(r.mesh.CustomDepthStencilValue,240+index);eq(r.mesh.bRenderCustomDepth,true);eq(r.mesh.CustomDepthStencilWriteMask,7);eq(r.mesh.materials[0],original[index])end
    eq(f.backend:status().components,4);eq(f.count('componentFields'),4);eq(f.stencilWrites,12);eq(f.count('componentReplaceField'),0);eq(f.count('materialCreateAndHold'),1)
    noNpcMaterialCalls(f);check(f.backend:stop('fields off'));f.untilState('idle',2400)
    for _,r in ipairs(records)do eq(r.mesh.CustomDepthStencilValue,18);eq(r.mesh.bRenderCustomDepth,false);eq(r.mesh.CustomDepthStencilWriteMask,4)end
    eq(f.backend:status().claims,0);noNpcMaterialCalls(f)
end)
test('fresh component capture field arm uses2 RPCs excluding its camera audit',function()
    local f=fixture(true,true);f.active();local native=f.record(3,'field-native')
    local r={mesh=native.mesh,ownership={identity=native.ownership.identity,owner=native.ownership.owner,root='field-discovery',path={}}}
    check(f.backend:offerComponent(r,'clothing'));f.events={};fieldAssigned(f,1)
    eq(#f.events-f.count('camera'),2);eq(f.count('componentCapture'),1);eq(f.count('componentCurrent'),0)
    eq(f.count('componentFields'),1);eq(f.count('componentRead'),0);eq(f.count('componentReplaceField'),0);eq(f.count('componentInvoke'),0)
    noNpcMaterialCalls(f);f.backend:stop();f.untilState('idle',1200)
    print('TRACE field-first2RPC excludingcamera: capture/privatebookkeeping/compound; no NPC MID/GetMaterial/hold')
end)
test('unchanged component audits do not write and tier changes preserve original restoration',function()
    local f=fixture(true,true);f.active();local r=f.record(3);check(f.backend:offerComponent(r,'clothing'));fieldAssigned(f,1)
    local writes=f.stencilWrites;f.events={};check(f.backend:auditComponent(r,'clothing'));fieldAssigned(f,1)
    eq(f.stencilWrites,writes);eq(f.count('componentFields'),1);eq(f.count('componentRead'),0);eq(f.count('componentCurrent'),0);eq(#f.events,1)
    check(f.backend:auditComponent(r,'gear'));fieldAssigned(f,1);eq(r.mesh.CustomDepthStencilValue,243);eq(f.stencilWrites,writes+1)
    f.backend:stop('mode change');f.untilState('idle',1200);eq(r.mesh.CustomDepthStencilValue,18)
    f.active();check(f.backend:offerComponent(r,'metal'));fieldAssigned(f,1);eq(r.mesh.CustomDepthStencilValue,244)
    f.backend:stop();f.untilState('idle',1200);eq(r.mesh.CustomDepthStencilValue,18);eq(f.backend:status().claims,0)
end)
test('field route uses one manager beyond32 roots and enforces512 component cap',function()
    local f=fixture(true,true);f.active()
    for index=1,33 do check(f.backend:offerComponent(f.record(1,'field-many-'..index),'skin'))end
    fieldAssigned(f,33);eq(f.backend:status().groupCapSkips,0);eq(f.count('materialCreateAndHold'),1)
    local generation=upvalue(f.backend.status,'g');eq(#generation.groups,33)
    for _,group in ipairs(generation.groups)do eq(group.manager,generation.fieldManager);check(group.owner==nil)end
    for index=34,512 do check(f.backend:offerComponent(f.record(1,'field-many-33'),'skin'))end
    check(not f.backend:offerComponent(f.record(1,'overflow'),'skin'));eq(#generation.records,512)
    f.backend:stop();f.untilState('idle',10000);eq(f.backend:status().claims,0);noNpcMaterialCalls(f)
end)
test('root retirement restores only that root and keeps other field jobs usable',function()
    local f=fixture(true,true);f.active();local a,b=f.record(1,'field-A'),f.record(1,'field-B')
    check(f.backend:offerComponent(a,'skin'));check(f.backend:offerComponent(b,'clothing'));fieldAssigned(f,2)
    check(f.backend:retireRoot('field-A','streamed out'));local generation=upvalue(f.backend.status,'g');local group=generation.byRoot['field-A']
    for _=1,1500 do if group.state=='retired'then break end;f.step()end
    eq(group.state,'retired');eq(a.mesh.CustomDepthStencilValue,18);eq(b.mesh.CustomDepthStencilValue,242)
    check(f.backend:auditComponent(b,'gear'));fieldAssigned(f,1);eq(b.mesh.CustomDepthStencilValue,243)
    check(not f.backend:offerComponent(f.record(1,'field-A'),'skin'));f.backend:stop();f.untilState('idle',1500)
    eq(b.mesh.CustomDepthStencilValue,18);noNpcMaterialCalls(f)
end)
test('field root metadata refuses root129 without allocating NPC owners or increasing native limits',function()
    local f=fixture(true,true);f.active()
    for index=1,129 do check(f.backend:offerComponent(f.record(1,'bounded-field-root-'..index),'clothing'))end
    local generation=upvalue(f.backend.status,'g')
    for _=1,10000 do if f.backend:status().cursor==130 then break end;f.step()end
    eq(f.backend:status().cursor,130);eq(f.backend:status().assignedSlots,128);eq(#generation.groups,128)
    eq(f.backend:status().groupCapSkips,1);eq(f.count('materialCreateAndHold'),1);noNpcMaterialCalls(f)
    f.backend:stop();f.untilState('idle',10000);eq(f.backend:status().claims,0)
end)
test('field stop before dispatch and after compound acknowledgment retains exact restoration intents',function()
    for _,stage in ipairs({'before','after'})do
        local f=fixture(true,true);f.active();local r=f.record(1);check(f.backend:offerComponent(r,'skin'))
        local generation=upvalue(f.backend.status,'g');local reached=false
        for _=1,1000 do
            local entry=generation.records[1];local job=entry.lease and entry.lease.pendingFields
            if stage=='before'and job and job.stage=='compoundFields'or stage=='after'and entry.lease and entry.lease.fieldsActive then reached=true;break end;f.step()
        end
        check(reached);local before=f.count('componentFields');check(f.backend:stop('partial field stop'))
        f.untilState('idle',1500);eq(r.mesh.bRenderCustomDepth,false);eq(r.mesh.CustomDepthStencilValue,18);eq(r.mesh.CustomDepthStencilWriteMask,4)
        local ordinary=0;for _,e in ipairs(f.events)do if e.op=='componentFields'and e.args[3]=='arm'then ordinary=ordinary+1 end end
        if stage=='before'then eq(before,0);eq(ordinary,0);eq(f.stencilWrites or 0,0)else eq(before,1);eq(ordinary,1);eq(f.count('componentFields'),2)end
        noNpcMaterialCalls(f)
    end
end)
test('field stop inside compound callback restores applied intents without another ordinary RPC',function()
    local f=fixture(true,true);f.active();local r=f.record(1);check(f.backend:offerComponent(r,'skin'))
    local cancelled=false;f.fieldAfter=function(_,_,_,restoring)
        if not restoring and not cancelled then cancelled=true;check(f.backend:stop('setter callback stop'))end
    end
    f.untilState('idle',2000);check(cancelled);eq(r.mesh.CustomDepthStencilWriteMask,4);eq(r.mesh.CustomDepthStencilValue,18);eq(r.mesh.bRenderCustomDepth,false)
    local ordinary=0;for _,e in ipairs(f.events)do if e.op=='componentFields'and e.args[3]=='arm'then ordinary=ordinary+1 end end
    eq(ordinary,1);noNpcMaterialCalls(f)
end)
test('unknown applied field write retires only its component and restores its partial intent',function()
    local f=fixture(true,true);f.active();local r=f.record(1);check(f.backend:offerComponent(r,'skin'))
    local threw=false;f.fieldAfter=function(_,_,_,restoring)if not restoring and not threw then threw=true;error('field applied then reply lost')end end
    local generation=upvalue(f.backend.status,'g');local entry
    for _=1,1800 do entry=generation.records[1];if entry.closed then break end;f.step()end
    check(threw and entry.closed);eq(entry.group.state,'retired');check(not entry.sourceState.retired,'closing the last part reclaims only empty metadata, not its source-root authority');eq(r.mesh.CustomDepthStencilWriteMask,4);eq(f.backend:status().rootRetirements,0)
    eq(f.count('componentFields'),2);f.backend:stop();f.untilState('idle',1200);noNpcMaterialCalls(f)
end)
test('component retirement preserves same-root siblings and permits clean fresh fullID reoffer',function()
    local f=fixture(true,true);f.active();local a,b=f.record(1,'shared-npc'),f.record(1,'shared-npc')
    check(f.backend:offerComponent(a,'skin'));check(f.backend:offerComponent(b,'clothing'));fieldAssigned(f,2)
    local generation=upvalue(f.backend.status,'g');local old=generation.records[1]
    check(f.backend:retireComponent(a,'part replaced'));check(f.backend:retireComponent(a,'duplicate retirement'))
    for _=1,100 do if old.closed then break end;f.step()end
    check(old.closed and old.lease.token.retired);eq(f.backend:status().assignedSlots,1);eq(f.backend:status().rootRetirements,0)
    eq(a.mesh.CustomDepthStencilValue,18);eq(b.mesh.CustomDepthStencilValue,242);check(f.backend:auditComponent(b,'gear'));fieldAssigned(f,1)
    local replacement=f.record(1,'shared-npc');replacement.mesh.address=a.mesh.address;replacement.ownership.identity=f.identity(replacement.mesh)
    replacement.ownership.owner=a.ownership.owner
    check(f.backend:offerComponent(replacement,'skin'));fieldAssigned(f,2)
    local fresh=generation.records[3];check(fresh.lease.token~=old.lease.token and fresh.record.ownership.identity.serial~=old.record.ownership.identity.serial)
    f.backend:stop('clean exit after component retirement');f.untilState('idle',1800)
    eq(replacement.mesh.CustomDepthStencilValue,18);eq(b.mesh.CustomDepthStencilValue,18);noNpcMaterialCalls(f)
end)
test('failed component cleanup keeps exact address blocked without revoking its NPC siblings',function()
    local f=fixture(true,true);f.active();local a,b=f.record(1,'shared-debt'),f.record(1,'shared-debt')
    check(f.backend:offerComponent(a,'skin'));check(f.backend:offerComponent(b,'clothing'));fieldAssigned(f,2)
    a.mesh.serial=a.mesh.serial+1;check(f.backend:retireComponent(a,'stale exact part'))
    for _=1,100 do if f.backend:status().componentCleanupDebt==1 then break end;f.step()end
    eq(f.backend:status().componentCleanupDebt,1);eq(f.backend:status().rootRetirements,0);check(not f.backend:offerComponent(a,'skin'))
    check(f.backend:auditComponent(b,'gear'));fieldAssigned(f,1);eq(b.mesh.CustomDepthStencilValue,243)
    local calls=f.count('componentFields');for _=1,40 do f.step()end;eq(f.count('componentFields'),calls,'failed cleanup has no automatic retry')
    f.backend:abandon('world gone');local before=#f.events;for _=1,4 do f.step()end;eq(#f.events,before);noNpcMaterialCalls(f)
end)
test('uncaptured component cancellation stays pure Lua and leaves its root open',function()
    local f=fixture(true,true);f.active();local r=f.record(1,'not-root-retired');r.ownership.nativeToken=nil
    check(f.backend:offerComponent(r,'skin'));check(f.backend:retireComponent(r,'no longer discovered'))
    for _=1,20 do f.step()end
    eq(f.count('componentCapture'),0);eq(f.count('componentCurrent'),0);eq(f.count('componentFields'),0);eq(f.backend:status().rootRetirements,0)
    check(f.backend:offerComponent(f.record(1,'not-root-retired'),'clothing'));fieldAssigned(f,1)
    f.backend:stop();f.untilState('idle',1200)
end)
test('whole root cleanup may close a previously queued component without a second release or false debt',function()
    local f=fixture(true,true);f.active();local a,b=f.record(1,'overlapping-root'),f.record(1,'overlapping-root')
    check(f.backend:offerComponent(a,'skin'));check(f.backend:offerComponent(b,'clothing'));fieldAssigned(f,2)
    check(f.backend:retireComponent(a,'part left'));check(f.backend:retireRoot('overlapping-root','actor root changed'))
    local generation=upvalue(f.backend.status,'g');local group=generation.byRoot['overlapping-root']
    for _=1,500 do if group.state=='retired'and f.backend:status().pendingComponentCleanup==0 then break end;f.step()end
    eq(group.state,'retired');check(generation.records[1].closed);eq(f.backend:status().componentCleanupDebt,0)
    eq(f.count('componentFields'),4,'two arms and two exact releases only');eq(a.mesh.CustomDepthStencilValue,18);eq(b.mesh.CustomDepthStencilValue,18)
    f.backend:stop();f.untilState('idle',1600);noNpcMaterialCalls(f)
end)

test('capacity compaction cannot reopen an individually queued component already closed by root cleanup',function()
    local priorPure=Backend.MAX_PURE_PHASES;Backend.MAX_PURE_PHASES=1 -- force a real bookkeeping-budget boundary before queued local cleanup
    local f=fixture(true,true);f.active();local a,b=f.record(1,'compact-overlap'),f.record(1,'compact-overlap')
    check(f.backend:offerComponent(a,'skin'));check(f.backend:offerComponent(b,'clothing'));fieldAssigned(f,2)
    check(f.backend:retireComponent(a,'part departed'));check(f.backend:retireRoot('compact-overlap','root retired'))
    local generation=upvalue(f.backend.status,'g');local old=generation.records[1];local group=old.group
    for _=1,500 do if group.state=='retired'and not f.backend:status().logicalPhasePending then break end;f.step()end
    check(old.closed and generation.componentCleanup[generation.componentCleanupHead]==old)
    for index=1,510 do check(f.backend:offerComponent(f.record(1,'queued-fill'),'gear'))end
    check(f.backend:offerComponent(f.record(1,'queued-fill'),'clothing'),'513th offer compacts the two exact closed records')
    check(not generation.closedLeases[old.lease],'compaction reclaimed the redundant closed lease map')
    Backend.MAX_PURE_PHASES=priorPure
    local releases=f.count('componentFields');for _=1,12 do f.step()end
    eq(f.backend:status().componentCleanupDebt,0);check(old.closed and old.state=='retired');eq(f.count('componentRetire'),2)
    check(f.count('componentFields')>=releases,'new live work may proceed while old queued cleanup is an inert completion')
    f.backend:stop();f.untilState('idle',12000);noNpcMaterialCalls(f)
end)

test('partial root debt then extinct acknowledgment closes first flight and admits a different second scope',function()
    local f=fixture(true,true);f.active();local gone,live=f.record(1,'partial-root'),f.record(1,'partial-root')
    check(f.backend:offerComponent(gone,'skin'));check(f.backend:offerComponent(live,'clothing'));fieldAssigned(f,2)
    local generation=upvalue(f.backend.status,'g');local group=generation.byRoot['partial-root']
    local goneToken=gone.ownership.nativeToken;local vacant=false;f.rpcReplies={}
    f.hook=function(op,_,token,action)
        if op=='componentFields'then
            f.rpcReplies.componentFields=nil
            if token==goneToken and action=='release'then
                if vacant then
                    for _,field in pairs(f.tupleNative[goneToken])do field.owned=false end
                    f.nativeReleased[goneToken]=true
                    f.rpcReplies.componentFields=table.pack({ok=false,reason='exact acquired identity extinct; no object restoration performed',owned=0})
                else f.rpcReplies.componentFields=table.pack({ok=false,reason='Identity9; not yet extinct',owned=3})end
            end
        elseif op=='generationEnd'then
            for _,fields in pairs(f.tupleNative)do for _,field in pairs(fields)do check(not field.owned,'real native ownership must close before end')end end
            check(not f.row and not f.cameraActive,'camera row must be verified removed before end')
        end
    end
    check(f.backend:retireRoot('partial-root','streaming retirement'))
    for _=1,500 do if group.state=='debt'and not f.backend:status().logicalPhasePending then break end;f.step()end
    eq(group.state,'debt');check(generation.closedLeases[generation.records[2].lease],'live sibling was already verified released and retired')
    eq(live.mesh.CustomDepthStencilValue,18);eq(gone.mesh.CustomDepthStencilValue,241)
    vacant=true;gone.mesh.alive=false -- only the explicit native empty-ledger reply may close this old lease
    f.backend:stop('ordinary exit after streaming');f.untilState('idle',1800)
    eq(f.ends,1);check(f.backend:status().cleanupAcknowledged and not f.row);noNpcMaterialCalls(f)
    local before=#f.events;f.scope={epoch='different-flight-2',targetProfile='injected',camera=0x40000,actor=0x50000,world=0x30000}
    f.ready.reflection.epoch=f.scope.epoch
    f.active();local fresh=f.record(1,'new-flight-root');check(f.backend:offerComponent(fresh,'skin'));fieldAssigned(f,1)
    for i=before+1,#f.events do eq(f.events[i].scope.epoch,'different-flight-2','second flight never reuses old scope')end
    f.backend:stop('second ordinary exit');f.untilState('idle',1800);eq(f.ends,2);eq(fresh.mesh.CustomDepthStencilValue,18)
    noNpcMaterialCalls(f)
end)

test('more than512 sequential acknowledged field retirements recycle bounded Lua capacity without reviving old roots',function()
    local f=fixture(true,true);f.active();local firstRoot,firstEntry
    for index=1,600 do
        local root={};local record=f.record(1,root)
        check(f.backend:offerComponent(record,'skin'),'fresh closed-capacity slot must be available at '..index);fieldAssigned(f,1)
        local generation=upvalue(f.backend.status,'g');local entry=generation.byAddress[record.ownership.identity.address][0]
        if index==1 then firstRoot,firstEntry=root,entry end
        if index%2==1 then check(f.backend:retireRoot(root,'sequential streaming retirement'))
        else check(f.backend:retireComponent(record,'sequential departed component'))end
        for _=1,100 do if entry.closed and entry.lease.token.retired and not entry.group.cleanup and not f.backend:status().logicalPhasePending then break end;f.step()end
        check(entry.closed and entry.lease.token.retired,'exact release plus native retire acknowledgment required')
        check(generation.fieldManager.components==0 and generation.fieldAdapter.componentCount==0,'live claim counts must decrement once')
        check(#generation.records<=512 and #generation.groups<=128 and generation.rootStateCount<=1024,'all existing capacities unchanged')
        check(#generation.componentCleanup<=64,'consumed cleanup prefix cannot retain lifetime roots and leases')
    end
    local generation=upvalue(f.backend.status,'g')
    check(not f.backend:offerComponent(f.record(1,firstRoot),'skin'),'old retained table-root retirement fence survives compaction')
    check(not generation.fieldManager:step(firstEntry.lease),'old exact lease cannot act on replacement storage')
    eq(f.count('componentRetire'),600);f.backend:stop('finish churn');f.untilState('idle',1800);noNpcMaterialCalls(f)
end)
test('near outfit jobs precede distant helpers while one oldest job remains fair',function()
    local f=fixture(true,true);f.active();local far={}
    for index=1,9 do far[index]=f.record(1,'priority-far-'..index);check(f.backend:offerComponent(far[index],'gear',100000+index))end
    local near={};for index=1,5 do near[index]=f.record(1,'priority-near-'..index);check(f.backend:offerComponent(near[index],'clothing',index))end
    fieldAssigned(f,1);eq(near[1].mesh.CustomDepthStencilValue,242);eq(far[1].mesh.CustomDepthStencilValue,18)
    fieldAssigned(f,5);eq(far[1].mesh.CustomDepthStencilValue,243,'oldest FIFO job runs after four nearest jobs')
    f.backend:stop('priority cleanup');f.untilState('idle',2000);noNpcMaterialCalls(f)
end)

test('near arrival cannot preempt an already started exact field continuation',function()
    local f=fixture(true,true);f.active();local far=f.record(1,'started-far');check(f.backend:offerComponent(far,'gear',100000))
    local generation=upvalue(f.backend.status,'g');f.step();local entry=generation.records[1];check(entry.started and entry.state~='active')
    local near=f.record(1,'arrived-near');check(f.backend:offerComponent(near,'skin',1));fieldAssigned(f,1)
    eq(far.mesh.CustomDepthStencilValue,243);eq(near.mesh.CustomDepthStencilValue,18);eq(generation.records[1],entry)
    fieldAssigned(f,2);eq(near.mesh.CustomDepthStencilValue,241);f.backend:stop();f.untilState('idle',1500)
end)

test('material changes are irrelevant and stale component restoration remains visible debt',function()
    local f=fixture(true,true);f.active();local r=f.record(1);check(f.backend:offerComponent(r,'clothing'));fieldAssigned(f,1)
    local changed=f.object('new-masked-outfit');r.mesh.materials[0]=changed;check(f.backend:auditComponent(r,'clothing'));fieldAssigned(f,1)
    eq(r.mesh.materials[0],changed);noNpcMaterialCalls(f)
    r.mesh.serial=r.mesh.serial+1;f.backend:stop('stale component');f.untilState('debt',1600)
    check(not f.backend:status().cleanupAcknowledged and not f.backend:status().detachedAcknowledged,'unresolved native field ownership needs a native terminal acknowledgment')
    local writes=f.count('componentFields');for _=1,100 do f.step()end;eq(f.count('componentFields'),writes)
    eq(r.mesh.materials[0],changed);noNpcMaterialCalls(f)
end)
test('field alias mutations cannot enqueue an audit on an old component authority',function()
    local f=fixture(true,true);f.active();local r=f.record(1);check(f.backend:offerComponent(r,'skin'));fieldAssigned(f,1)
    local alias={mesh=r.mesh,ownership={identity=copy(r.ownership.identity),owner=copy(r.ownership.owner),root=r.ownership.root}}
    alias.ownership.identity.object=r.mesh;alias.ownership.owner.object=r.ownership.owner.object
    alias.ownership.identity.serial=alias.ownership.identity.serial+1
    check(not f.backend:auditComponent(alias,'metal'));local calls=#f.events;eq(#f.events,calls)
    f.backend:stop();f.untilState('idle',1600);eq(r.mesh.CustomDepthStencilValue,18)
end)
test('field epoch loss abandons queued compound audit with zero stale component callbacks',function()
    local f=fixture(true,true);f.active();local r=f.record(1);check(f.backend:offerComponent(r,'skin'));fieldAssigned(f,1)
    check(f.backend:auditComponent(r,'skin'));local generation=upvalue(f.backend.status,'g')
    check(generation.auditCount==1 and not f.backend:status().logicalPhasePending);local before=#f.events
    f.step(0,{epoch='world-2',targetProfile='injected'});eq(f.backend:status().state,'abandoned');eq(#f.events,before)
    for _=1,30 do f.step(0,{epoch='world-2',targetProfile='injected'})end;eq(#f.events,before)
end)
test('field bookkeeping and guarded native tuple use two first-arm RPCs',function()
    local f=fixture(true,true);f.active();local native=f.record(3,'field-coalesced')
    local record={mesh=native.mesh,ownership={identity=native.ownership.identity,owner=native.ownership.owner,root='discovery-coalesced',path={}}}
    check(f.backend:offerComponent(record,'skin'));f.events={};local pumps=0
    for _=1,40 do
        if f.backend:status().assignedSlots==1 and not f.backend:status().logicalPhasePending then break end
        f.step();pumps=pumps+1
    end
    eq(f.backend:status().assignedSlots,1);check(pumps<=20,'pure bookkeeping must not consume extra empty pumps: '..pumps)
    eq(#f.events-f.count('camera'),2);eq(f.count('componentFields'),1);eq(f.count('componentReplaceField'),0);eq(f.stencilWrites,3);noNpcMaterialCalls(f)
    print('TRACE coalesced field-first '..pumps..' pumps, '..(#f.events-f.count('camera'))..' native RPCs excluding camera')
    check(f.backend:stop('coalesced cleanup'));f.untilState('idle',1200)
    eq(native.mesh.CustomDepthStencilValue,18);eq(native.mesh.bRenderCustomDepth,false);eq(native.mesh.CustomDepthStencilWriteMask,4)
end)
test('cancellation at capture prevents coalesced group admission and ordinary field writes',function()
    local f=fixture(true,true);f.active();local native=f.record(1,'cancel-coalesced')
    local record={mesh=native.mesh,ownership={identity=native.ownership.identity,owner=native.ownership.owner,root='cancel-discovery',path={}}}
    local stopped=false;f.hook=function(op)if op=='componentCapture'and not stopped then stopped=true;check(f.backend:stop('capture callback'))end end
    check(f.backend:offerComponent(record,'skin'));f.untilState('idle',1200)
    check(stopped);eq(f.count('componentReplaceField'),0);eq(f.count('componentFields'),0);eq(native.mesh.CustomDepthStencilValue,18);noNpcMaterialCalls(f)
end)
test('coalesced phases use the fresh pump clock after a yielded RPC',function()
    local f=fixture(true,true);f.active();local native=f.record(1,'fresh-clock')
    local record={mesh=native.mesh,ownership={identity=native.ownership.identity,owner=native.ownership.owner,root='fresh-clock-discovery',path={}}}
    check(f.backend:offerComponent(record,'skin'));f.events={};f.step(0);eq(f.events[#f.events].op,'camera')
    f.step(1);eq(f.events[#f.events].op,'componentCapture')
    f.step(1);eq(f.events[#f.events].op,'camera','due camera audit must not inherit an earlier coroutine clock')
    check(f.backend:stop('clock cleanup'));f.untilState('idle',1200);noNpcMaterialCalls(f)
end)
local function historicalFieldCleanup(history,pureCap)
    local f=fixture(true,true);check(f.backend:start(f.scope,5));f.untilState('armed');check(f.backend:activate());f.untilState('active')
    local records={}
    for i=1,history do records[i]=f.record(1,'history-root-'..(i%4));check(f.backend:offerComponent(records[i],'clothing'))end
    fieldAssigned(f,history)
    for _,record in ipairs(records)do check(f.backend:retireComponent(record,'old streamed component'))end
    for _=1,4000 do
        if f.backend:status().pendingComponentCleanup==0 and not f.backend:status().logicalPhasePending then break end
        f.step()
    end
    eq(f.backend:status().pendingComponentCleanup,0)
    local generation=upvalue(f.backend.status,'g')
    for _,entry in ipairs(generation.records)do
        check(entry.closed and generation.closedLeases[entry.lease],'history must be genuinely restored and retired')
        eq(entry.record.mesh.CustomDepthStencilValue,18);eq(entry.record.mesh.bRenderCustomDepth,false)
    end
    noNpcMaterialCalls(f);f.events={};local previousCap=Backend.MAX_PURE_PHASES;Backend.MAX_PURE_PHASES=pureCap
    check(f.backend:stop('history exit'));local pumps,purePumps=0,0
    while f.backend:status().state~='idle'and pumps<1800 do
        local before=#f.events;local _,steps=f.backend:tick(f.scope,0,Backend.MAX_STEPS)
        check(steps<=1 and #f.events-before<=1,'cleanup tick cannot batch native RPCs')
        if #f.events==before then purePumps=purePumps+1 end;pumps=pumps+1
    end
    Backend.MAX_PURE_PHASES=previousCap
    eq(f.backend:status().state,'idle');eq(f.backend:status().claims,0);check(f.backend:status().cleanupAcknowledged)
    local sequence={};for _,event in ipairs(f.events)do sequence[#sequence+1]=event.op..(event.op=='camera'and':'..event.args[2]or'')end
    noNpcMaterialCalls(f);return f,pumps,purePumps,table.concat(sequence,',')
end

test('bounded stopping skips262closed-history records without adding exit pumps or skipping RPCs',function()
    eq(Backend.MAX_PURE_PHASES,8)
    local emptySlow,emptyFast
    for _,history in ipairs({0,262})do
        -- One phase is the previous cleanup cadence; admission/history creation
        -- uses the unchanged normal8-phase cap in both independent fixtures.
        local _,slow,slowPure,slowRPC=historicalFieldCleanup(history,1)
        local f,fast,fastPure,fastRPC=historicalFieldCleanup(history,8)
        eq(fastRPC,slowRPC,'cleanup RPC sequence must stay identical');check(fast<slow,'empty cleanup must improve')
        if history==0 then emptySlow,emptyFast=slow,fast
        else check(slow<=emptySlow+1,'only the one field manager handoff may add a pure frame');check(fast<=emptyFast+1 and fast<=10)end
        check(fastPure<slowPure,'pure cleanup frames must coalesce');eq(Backend.MAX_PURE_PHASES,8)
        print('TRACE field cleanup history='..history..' one-phase='..slow..' bounded8='..fast..' pure='..slowPure..'/'..fastPure..' identical_rpc='..fastRPC)
        -- Same scheduler/transport may enter a new WhiteHot generation only
        -- after the previous exact camera/claim cleanup reached idle.
        f.active();eq(f.mode,3);local fresh=f.record(1,'new-white-hot');check(f.backend:offerComponent(fresh,'skin'));fieldAssigned(f,1)
        eq(fresh.mesh.CustomDepthStencilValue,241);check(f.backend:stop('new WhiteHot exit'));f.untilState('idle',100)
        eq(fresh.mesh.CustomDepthStencilValue,18);eq(f.backend:status().claims,0)
    end
end)

test('active stop callback ends coalesced admission before queued sibling ordinary writes',function()
    local f=fixture(true,true);f.active();local first,second=f.record(1,'cancel-exit'),f.record(1,'cancel-exit')
    check(f.backend:offerComponent(first,'skin'));check(f.backend:offerComponent(second,'clothing'))
    local generation=upvalue(f.backend.status,'g');local cancelled=false
    f.fieldAfter=function(_,_,_,restoring)if not restoring and not cancelled then cancelled=true;check(f.backend:stop('arm callback exit'))end end
    for _=1,100 do if cancelled then break end;f.step()end
    check(cancelled);eq(generation.stage,'cameraStop');eq(generation.cursor,1,'cancelled phase cannot spend its remaining active budget on cleanup')
    check(not f.backend:status().logicalPhasePending);f.untilState('idle',100)
    local arms=0;for _,event in ipairs(f.events)do if event.op=='componentFields'and event.args[3]=='arm'then arms=arms+1 end end
    eq(arms,1);eq(first.mesh.CustomDepthStencilValue,18);eq(second.mesh.CustomDepthStencilValue,18)
    eq(first.mesh.bRenderCustomDepth,false);eq(second.mesh.bRenderCustomDepth,false);noNpcMaterialCalls(f)
end)

test('failed native field release remains explicit busy debt after stopping coalescing',function()
    local f=fixture(true,true);f.active();local record=f.record(1,'failed-release');check(f.backend:offerComponent(record,'skin'));fieldAssigned(f,1)
    local failed=false;f.hook=function(op,_,_,action)
        if op=='componentFields'and action=='release'then failed=true;f.current=false end
    end
    check(f.backend:stop('native release refusal'));f.untilState('debt',100);check(failed)
    local status=f.backend:status();check(not status.cleanupAcknowledged and not status.detachedAcknowledged and not status.emptyGeneration)
    local generation=upvalue(f.backend.status,'g');check(generation.records[1].lease.compoundIntent and not generation.records[1].closed)
    check(not f.backend:start(f.scope,3),'failed restore cannot start WhiteHot over owned field debt')
    eq(record.mesh.CustomDepthStencilValue,241);local calls=#f.events
    f.current=true;f.hook=nil;for _=1,40 do f.step()end
    eq(#f.events,calls,'latched restoration debt has no blind native retry');eq(f.backend:status().state,'debt')
    check(not f.backend:start(f.scope,3));noNpcMaterialCalls(f)
end)
test('field stop removes the owned compositor before any of262 exact component releases',function()
    local f=fixture(true,true);f.active();local records={}
    for index=1,262 do records[index]=f.record(1,'large-exit-'..index%16);check(f.backend:offerComponent(records[index],'clothing'))end
    fieldAssigned(f,262);f.events={};check(f.backend:stop('large visible exit'))
    for pump=1,3 do
        f.step();if not f.row then break end
    end
    check(not f.row and not f.cameraActive,'visible thermal must stop without waiting for hundreds of field releases')
    eq(f.events[1].op,'camera');eq(f.events[1].args[2],'remove')
    eq(records[262].mesh.CustomDepthStencilValue,242,'early row removal is not field restoration')
    check(not f.backend:status().cleanupAcknowledged);check(not f.backend:start(f.scope,3),'owned field cleanup still blocks reuse')
    f.untilState('idle',1200);eq(f.count('camera'),1,'no duplicate successful camera removal')
    local releases=0;for _,event in ipairs(f.events)do if event.op=='componentFields'then eq(event.args[3],'release');releases=releases+1 end end
    eq(releases,262);for _,record in ipairs(records)do eq(record.mesh.CustomDepthStencilValue,18);eq(record.mesh.bRenderCustomDepth,false)end
    eq(f.count('generationEnd'),1);check(f.backend:status().cleanupAcknowledged);noNpcMaterialCalls(f)
end)
test('failed early camera removal cannot skip field restoration or acknowledge cleanup',function()
    local f=fixture(true,true);f.active();local record=f.record(1,'failed-early-remove')
    check(f.backend:offerComponent(record,'skin'));fieldAssigned(f,1)
    f.rpcReplies={camera=table.pack(false,'owned row remains')};check(f.backend:stop('row removal failure'));f.untilState('debt',120)
    eq(record.mesh.CustomDepthStencilValue,18);eq(record.mesh.bRenderCustomDepth,false)
    check(f.row and f.cameraActive);check(not f.backend:status().cameraRowRemoved);check(not f.backend:status().cleanupAcknowledged)
    eq(f.count('generationEnd'),0);check(not f.backend:start(f.scope,3));noNpcMaterialCalls(f)
end)
test('known native Identity9 release retries reach stable extinction then a different second flight',function()
    local f=fixture(true,true);f.active();local gone,live=f.record(1,'transition-root'),f.record(1,'transition-root')
    check(f.backend:offerComponent(gone,'skin'));check(f.backend:offerComponent(live,'clothing'));fieldAssigned(f,2)
    local token=gone.ownership.nativeToken;local generation=upvalue(f.backend.status,'g');local attempts,pumps=0,{}
    f.rpcReplies={};f.hook=function(op,_,nativeToken,action)
        if op=='componentFields'then
            f.rpcReplies.componentFields=nil
            if nativeToken==token and action=='release'then
                attempts=attempts+1;pumps[#pumps+1]=generation.pump
                check(not f.row,'compositor must already be removed while identity transition waits')
                if attempts<3 then
                    f.rpcReplies.componentFields=table.pack({ok=false,reason='component_field:status=9;host=0',owned=3,retryable=true})
                    check(not f.backend:status().cleanupAcknowledged and not f.backend:start(f.scope,3))
                else
                    -- Models the existing native post-Host stable weak-slot
                    -- ACK. It never writes or queries the extinct UObject.
                    gone.mesh.alive=false
                    for _,field in pairs(f.tupleNative[token])do field.owned=false end
                    f.nativeReleased[token]=true
                    f.rpcReplies.componentFields=table.pack({ok=false,reason='identity extinct; no object restoration performed',owned=0})
                end
            end
        elseif op=='generationEnd'then
            for _,fields in pairs(f.tupleNative)do for _,field in pairs(fields)do check(not field.owned)end end
        end
    end
    check(f.backend:stop('pending-kill transition'));f.untilState('idle',200);eq(attempts,3)
    check(pumps[1]<pumps[2]and pumps[2]<pumps[3],'every retry must be a later scheduler pump')
    eq(live.mesh.CustomDepthStencilValue,18);check(f.backend:status().cleanupAcknowledged);eq(f.ends,1)
    f.hook=nil;f.rpcReplies=nil;f.scope={epoch='second-scope',targetProfile='injected',camera=0x40000,actor=0x50000,world=0x60000}
    f.ready.reflection.epoch=f.scope.epoch;f.active();local fresh=f.record(1,'after-transition')
    check(f.backend:offerComponent(fresh,'clothing'));fieldAssigned(f,1);check(f.backend:stop('second exit'));f.untilState('idle',150)
    eq(f.ends,2);eq(fresh.mesh.CustomDepthStencilValue,18);noNpcMaterialCalls(f)
end)
test('three still-owned Identity9 release results exhaust recovery without clearing debt',function()
    local f=fixture(true,true);f.active();local record=f.record(1,'permanent-transition')
    check(f.backend:offerComponent(record,'skin'));fieldAssigned(f,1)
    f.rpcReplies={componentFields=table.pack({ok=false,reason='component_field:status=9;host=0',owned=3,retryable=true})}
    local first=f.count('componentFields');check(f.backend:stop('no stable extinction'));f.untilState('debt',200)
    eq(f.count('componentFields')-first,3);eq(record.mesh.CustomDepthStencilValue,241)
    local entry=upvalue(f.backend.status,'g').records[1];check(entry.lease.compoundIntent and entry.lease.fieldsActive and not entry.closed)
    check(not f.backend:status().cleanupAcknowledged and not f.backend:start(f.scope,3));eq(f.count('generationEnd'),0)
    local calls=#f.events;for _=1,30 do f.step()end;eq(#f.events,calls,'exhausted recovery is finite');noNpcMaterialCalls(f)
end)
test('stop inside an already entered streaming release counts that attempt in the same three-call bound',function()
    local f=fixture(true,true);f.active();local record=f.record(1,'streaming-stop-transition')
    check(f.backend:offerComponent(record,'skin'));fieldAssigned(f,1)
    f.rpcReplies={componentFields=table.pack({ok=false,reason='component_field:status=9;host=0',owned=3,retryable=true})}
    local releases=0;f.hook=function(op,_,_,action)if op=='componentFields'and action=='release'then
        releases=releases+1;if releases==1 then check(f.backend:stop('release callback exit'))end
    end end
    check(f.backend:retireComponent(record,'streaming departure'));f.untilState('debt',200);eq(releases,3)
    check(not f.backend:status().cleanupAcknowledged and not f.backend:start(f.scope,3));eq(record.mesh.CustomDepthStencilValue,241)
end)
test('unknown or wrong-scope release outcomes cannot acquire bounded retry permission',function()
    for _,fault in ipairs({'unknown','world'})do
        local f=fixture(true,true);f.active();local record=f.record(1,'unsafe-retry-'..fault)
        check(f.backend:offerComponent(record,'skin'));fieldAssigned(f,1);local releases=0
        local entry=upvalue(f.backend.status,'g').records[1]
        f.hook=function(op,_,_,action)if op=='componentFields'and action=='release'then
            releases=releases+1
            if fault=='unknown'then error('release delivery unknown')else f.scope.epoch='changed-during-release' end
        end end
        check(f.backend:stop('unknown recovery deny'));f.untilState(fault=='world'and'abandoned'or'debt',150)
        eq(releases,1);check(not f.backend:status().cleanupAcknowledged)
        eq(record.mesh.CustomDepthStencilValue,fault=='unknown'and 241 or 18,'an unacknowledged callback may already have applied the restore')
        check(entry.lease.compoundIntent,'unknown/scope loss retains the exact unresolved intent')
        check(not f.backend:start(f.scope,3));eq(f.count('generationEnd'),0);noNpcMaterialCalls(f)
    end
end)
local function rejectedEmptyFieldArm(f,root)
    f.active();local record=f.record(1,root);check(f.backend:offerComponent(record,'clothing'))
    local failed=false;f.hook=function(op,_,_,action)
        if op=='componentFields'and action=='arm'then failed=true;f.customDepth=1 end
    end
    for _=1,100 do if failed then break end;f.step()end
    check(failed);local generation=upvalue(f.backend.status,'g');local entry=generation.records[1]
    eq(entry.lease.lastFieldsResult,false);check(entry.lease.compoundIntent and entry.lease.poisoned)
    eq(f.stencilWrites or 0,0,'arm failure must precede every field setter')
    eq(next(f.tupleNative[record.ownership.nativeToken]),nil,'native fixture ledger must actually contain no field intent')
    f.hook=nil;f.customDepth=3;record.mesh.serial=record.mesh.serial+1
    return record,generation,entry
end
test('failed no-setter arm and stale component empty ledger release close stop before a new WhiteHot generation',function()
    local f=fixture(true,true);local record,_,entry=rejectedEmptyFieldArm(f,'empty-native-ledger')
    check(f.backend:stop('empty native field ledger'));f.untilState('idle',120)
    eq(f.count('componentFields'),2,'one failed arm and one native release acknowledgment')
    eq(f.events[#f.events].op,'generationEnd','independent generation closure must still run');eq(f.ends,1)
    eq(f.stencilWrites or 0,0);eq(record.mesh.CustomDepthStencilValue,18);eq(record.mesh.bRenderCustomDepth,false)
    check(entry.lease.token.retired and entry.lease.poisoned,'whole-generation retirement preserves poison')
    eq(entry.lease.compoundOwned,0);check(not entry.lease.compoundIntent and not entry.lease.fieldsActive)
    eq(entry.lease.lastFieldsResult,true);eq(entry.lease.lastFieldsReason,'native field ledger empty; physical restoration not claimed')
    eq(f.backend:status().claims,0);check(f.backend:status().cleanupAcknowledged)
    f.active();eq(f.mode,3);local fresh=f.record(1,'fresh-white-hot-after-empty-ack')
    check(f.backend:offerComponent(fresh,'skin'));fieldAssigned(f,1);eq(fresh.mesh.CustomDepthStencilValue,241)
    check(f.backend:stop('fresh WhiteHot stop'));f.untilState('idle',120);eq(fresh.mesh.CustomDepthStencilValue,18)
    eq(f.backend:status().claims,0);eq(f.ends,2);noNpcMaterialCalls(f)
end)
test('empty field acknowledgment cannot bypass a rejected independent generation closure',function()
    local f=fixture(true,true);local _,_,entry=rejectedEmptyFieldArm(f,'empty-ledger-generation-refusal')
    f.rpcReplies={generationEnd=table.pack(false)};check(f.backend:stop('native generation remains busy'));f.untilState('debt',120)
    check(entry.lease.token.retired and not entry.lease.compoundIntent);eq(f.backend:status().claims,0)
    check(not f.backend:status().cleanupAcknowledged);eq(f.backend:status().reason,'native generation debt')
    check(not f.backend:start(f.scope,3));local calls=#f.events;for _=1,20 do f.step()end
    eq(#f.events,calls,'empty field acknowledgment cannot trigger blind generation retries');noNpcMaterialCalls(f)
end)
test('real armed field intent survives stale owner release and blocks WhiteHot restart',function()
    local f=fixture(true,true);f.active();local record=f.record(1,'owned-stale-owner');check(f.backend:offerComponent(record,'skin'));fieldAssigned(f,1)
    local generation=upvalue(f.backend.status,'g');local entry=generation.records[1];eq(entry.lease.compoundOwned,7)
    record.ownership.owner.object.serial=record.ownership.owner.object.serial+1
    check(f.backend:stop('stale owner with real field intent'));f.untilState('debt',120)
    check(entry.lease.compoundIntent and entry.lease.fieldsActive and not entry.closed);eq(entry.lease.compoundOwned,7)
    eq(entry.lease.lastFieldsResult,false);check(not f.backend:status().cleanupAcknowledged and not f.backend:status().detachedAcknowledged)
    eq(record.mesh.CustomDepthStencilValue,241);eq(f.count('generationEnd'),0)
    check(not f.backend:start(f.scope,3));local calls=#f.events;for _=1,20 do f.step()end;eq(#f.events,calls)
    noNpcMaterialCalls(f)
end)
test('field bootstrap accepts inert discovery but cannot capture or write until active',function()
    local f=fixture(true,true);check(f.backend:start(f.scope,3))
    local native=f.record(1,'warm-native');local record={mesh=native.mesh,ownership={identity=native.ownership.identity,owner=native.ownership.owner,root='warm-discovery',path={}}}
    check(f.backend:offerComponent(record,'clothing'));check(not f.backend:offerComponent(record,'clothing'))
    f.beginReply={contract=Native.CONTRACT,status='Pending',step=0}
    for _=1,12 do f.step();eq(f.backend:status().active,false);eq(f.count('componentCapture'),0);eq(f.count('componentFields'),0);eq(f.count('materialCreateAndHold'),0)end
    f.beginReply=nil;f.untilState('armed');eq(f.count('componentCapture'),0);eq(f.count('componentFields'),0)
    check(f.backend:activate());f.untilState('active');fieldAssigned(f,1)
    eq(f.count('componentCapture'),1);eq(native.mesh.CustomDepthStencilValue,242);noNpcMaterialCalls(f)
    check(f.backend:stop('warm cleanup'));f.untilState('idle',1200);eq(native.mesh.CustomDepthStencilValue,18)
end)

test('queued pre-Begin field discovery cancels without any native acquisition or cleanup',function()
    local f=fixture(true,true);check(f.backend:start(f.scope,3));local native=f.record(1,'cancel-warm')
    check(f.backend:offerComponent(native,'skin'));eq(#f.events,0)
    check(f.backend:stop('cancel before Begin'));eq(f.backend:status().state,'idle');eq(#f.events,0)
    eq(native.mesh.CustomDepthStencilValue,18);check(f.backend:status().emptyGeneration)
    local generic=fixture(true,false);check(generic.backend:start(generic.scope,3));check(not generic.backend:offer(generic.record(1),0,'skin'),'generic adapter cannot queue before active')
end)

test('retired preactivation discovery cannot produce a capture or field write later',function()
    local f=fixture(true,true);check(f.backend:start(f.scope,3));local native=f.record(1,'retired-warm-root')
    check(f.backend:offerComponent(native,'skin'));check(f.backend:retireRoot(native.ownership.root,'warm root changed'))
    f.untilState('armed');check(f.backend:activate());f.untilState('active')
    for _=1,40 do f.step()end
    eq(f.count('componentCapture'),0);eq(f.count('componentFields'),0);eq(f.count('componentReplaceField'),0)
    eq(native.mesh.CustomDepthStencilValue,18);check(f.backend:stop('retired warm cleanup'));f.untilState('idle',1200);noNpcMaterialCalls(f)
end)

test('read-only preparation requires a begun idle phase and publishes progress without owner authority',function()
    local f=fixture(true,true);check(not f.backend:canPrepare());check(not f.backend:prepare(f.scope));eq(#f.events,0)
    check(f.backend:start(f.scope,3));check(not f.backend:prepare(f.scope));eq(#f.events,0)
    f.beginReply={contract=Native.CONTRACT,status='Pending',step=1};f.step();check(f.backend:canPrepare())
    f.prepareReply={contract=Native.CONTRACT,status='Pending',step=4,prepareOnly=true}
    local result=f.backend:prepare(f.scope);check(result and result.prepareOnly);eq(f.backend:status().bootstrapProgress,4)
    eq(f.count('generationPrepare'),1);eq(f.count('generationBegin'),1);eq(f.count('materialCreateAndHold'),0);eq(f.backend:status().claims,0)
    check(not f.backend:prepare({epoch='foreign',targetProfile=f.scope.targetProfile}));eq(f.count('generationPrepare'),1)
    f.prepareReply={contract=Native.CONTRACT,status='Pending',step=5,prepareOnly=false};check(f.backend:prepare(f.scope));check(not f.backend:canPrepare())
    check(not f.backend:prepare(f.scope));eq(f.count('generationPrepare'),2)
    f.beginReply=nil;f.step();eq(f.count('generationBegin'),2);eq(f.count('materialCreateAndHold'),0)
end)

test('prepare-only malformed backward or Ready packets fail closed without writer creation',function()
    for _,packet in ipairs({{contract=Native.CONTRACT,status='Ready',step=4,prepareOnly=true},
        {contract=Native.CONTRACT,status='Pending',step=4},
        {contract=Native.CONTRACT,status='Pending',step=4,prepareOnly='true'},
        {contract=Native.CONTRACT,status='Pending',step=2,prepareOnly=true},
        {contract=Native.CONTRACT,status='Pending',step=257,prepareOnly=true}})do
        local f=fixture(true,true);check(f.backend:start(f.scope,3));f.beginReply={contract=Native.CONTRACT,status='Pending',step=3};f.step()
        f.prepareReply=packet;check(not f.backend:prepare(f.scope));eq(f.backend:status().state,'unavailable');eq(f.count('materialCreateAndHold'),0);eq(f.count('componentFields'),0)
    end
end)

test('prepare callback cancellation cannot advance or resume a normal writer phase',function()
    local f=fixture(true,true);check(f.backend:start(f.scope,3));f.beginReply={contract=Native.CONTRACT,status='Pending',step=1};f.step()
    f.prepareReply={contract=Native.CONTRACT,status='Pending',step=2,prepareOnly=true}
    f.hook=function(op)if op=='generationPrepare'then check(f.backend:stop('prepare callback cancel'))end end
    check(not f.backend:prepare(f.scope));check(not f.backend:canPrepare());eq(f.backend:status().bootstrapProgress,1)
    f.untilState('idle');eq(f.count('generationBegin'),1);eq(f.count('materialCreateAndHold'),0);eq(f.count('componentFields'),0)
end)

test('temporary View preparation boundary reopens after normal Begin cold progress advances',function()
    local f=fixture(true,true);check(f.backend:start(f.scope,3));f.beginReply={contract=Native.CONTRACT,status='Pending',step=0};f.step()
    f.prepareReply={contract=Native.CONTRACT,status='Pending',step=0,prepareOnly=false};check(f.backend:prepare(f.scope));check(not f.backend:canPrepare())
    f.beginReply={contract=Native.CONTRACT,status='Pending',step=1};f.step();check(f.backend:canPrepare(),'normal Begin progress must reopen readonly preparation')
    f.prepareReply={contract=Native.CONTRACT,status='Pending',step=2,prepareOnly=true};check(f.backend:prepare(f.scope));eq(f.backend:status().bootstrapProgress,2)
    eq(f.count('generationBegin'),2);eq(f.count('generationPrepare'),2);eq(f.count('materialCreateAndHold'),0)
end)
test('pending-kill active cleanup retries one exact restoring lease after backoff and reclaims capacity on stable extinction',function()
    local f=fixture(true,true);f.active();local row=f.record(1,'active-transient-root');check(f.backend:offerComponent(row,'skin'));fieldAssigned(f,1)
    local token=row.ownership.nativeToken;local stable=false;local releases=0;f.rpcReplies={}
    f.hook=function(op,_,t,action)if op=='componentFields'and t==token and action=='release'then
        releases=releases+1
        if stable then
            for _,field in pairs(f.tupleNative[token])do field.owned=false end;f.nativeReleased[token]=true
            f.rpcReplies.componentFields=table.pack({ok=false,reason='native exact24byte slot extinct; no old-object restoration',owned=0})
        else f.rpcReplies.componentFields=table.pack({ok=false,reason='Identity9 pending-kill slot not extinct',owned=7,retryable=true})end
    end end
    check(f.backend:retireRoot(row.ownership.root,'streamed attachment departed'))
    for _=1,100 do if f.backend:status().rootCleanupDebt==1 then break end;f.step(0)end
    eq(f.backend:status().rootCleanupDebt,1);eq(releases,1)
    for _=1,20 do f.step(.5)end;eq(releases,1,'no immediate active retry loop')
    stable=true;for _=1,50 do f.step(1.1);if f.backend:status().rootCleanupDebt==0 then break end end
    eq(releases,2);eq(f.backend:status().rootCleanupDebt,0);eq(f.backend:status().components,1)
    local generation=upvalue(f.backend.status,'g');check(generation.records[1].closed and generation.records[1].lease.token.retired)
    local fresh=f.record(1,'other-live-root');check(f.backend:offerComponent(fresh,'clothing'));f.rpcReplies=nil;f.hook=nil;fieldAssigned(f,1)
    check(f.backend:stop('exit after actual extinction'));f.untilState('idle',200);check(f.backend:status().cleanupAcknowledged);eq(f.quarantineEnds,nil);noNpcMaterialCalls(f)
end)
test('persistent active identity debt has finite delayed retries and never acquires ordinary write permission',function()
    local f=fixture(true,true);f.active();local row=f.record(1,'active-permanent-root');check(f.backend:offerComponent(row,'skin'));fieldAssigned(f,1)
    local releases=0;f.rpcReplies={};f.hook=function(op,_,_,action)if op=='componentFields'and action=='release'then
        releases=releases+1;f.rpcReplies.componentFields=table.pack({ok=false,reason='Identity9 unchanged old slot',owned=7,retryable=true})
    end end
    check(f.backend:retireComponent(row,'pending-kill'))
    for _=1,100 do f.step(0);if f.backend:status().componentCleanupDebt==1 then break end end
    for second=1,12 do for _=1,12 do f.step(second*1.1)end end
    eq(releases,1+Backend.MAX_ACTIVE_RELEASE_RETRIES);eq(f.backend:status().componentCleanupDebt,1)
    eq(row.mesh.CustomDepthStencilValue,241);eq(f.backend:status().assignedSlots,0);noNpcMaterialCalls(f)
end)
test('exact clean self-retired discovery can be offered again while mismatched records and retired roots stay fenced',function()
    local f=fixture(true,true);f.active();local native=f.record(1,'reacquire-root')
    local discovery={mesh=native.mesh,ownership={identity=native.ownership.identity,owner=native.ownership.owner,root=native.ownership.root,path={}}}
    check(f.backend:offerComponent(discovery,'skin'));fieldAssigned(f,1);local old=upvalue(f.backend.status,'g').records[1]
    check(f.backend:retireComponent(discovery,'benign source path changed'))
    for _=1,100 do f.step(0);if old.closed and not f.backend:status().logicalPhasePending then break end end
    check(old.closed and old.lease.token.retired)
    local prior=native.ownership.nativeToken;local proof={identity=native.ownership.identity,owner=native.ownership.owner,root=native.ownership.root,
        rootToken=native.ownership.rootToken,world=native.ownership.world,path={},nativeToken='fresh-capability-same-leaf'}
    f.proofs[prior]=nil;f.proofs[proof.nativeToken]=proof
    check(f.backend:auditComponent(discovery,'clothing'));fieldAssigned(f,1);eq(native.mesh.CustomDepthStencilValue,242)
    local alias=copy(discovery);alias.mesh=discovery.mesh;alias.ownership.identity.object=discovery.mesh;alias.ownership.owner.object=discovery.ownership.owner.object
    alias.ownership.identity.serial=alias.ownership.identity.serial+1;check(not f.backend:auditComponent(alias,'skin'))
    check(f.backend:stop('reacquisition exit'));f.untilState('idle',200);noNpcMaterialCalls(f)
end)
test('real active multi-root streaming churn detaches owned field debt without retaining the global flight gate',function()
    local f=fixture(true,true);f.allowFieldQuarantine=true;f.active();local rows={}
    for root=1,16 do
        local owner
        for part=1,10 do
            local row=f.record(1,'streaming-root-'..root)
            if owner then row.ownership.owner=owner else owner=row.ownership.owner end
            rows[#rows+1]=row;check(f.backend:offerComponent(row,'clothing'))
        end
    end
    fieldAssigned(f,160)
    for root=1,16 do
        rows[(root-1)*10+1].ownership.owner.object.serial=rows[(root-1)*10+1].ownership.owner.object.serial+1
        check(f.backend:retireRoot('streaming-root-'..root,'discovery root identity changed'))
    end
    for _=1,3000 do if f.backend:status().rootCleanupDebt==16 then break end;f.step()end
    eq(f.backend:status().rootCleanupDebt,16)
    local releases=f.count('componentFields');check(f.backend:stop('user toggled thermal off after active identity loss'))
    f.untilState('idle',1000)
    check(not f.row and not f.cameraActive);eq(f.backend:status().claims,0)
    check(f.backend:status().detachedAcknowledged and not f.backend:status().cleanupAcknowledged)
    eq(f.backend:status().quarantinedFieldDebt,160);eq(#f.fieldQuarantineLedger,160)
    eq(f.count('componentFields'),releases+Backend.MAX_STOP_DEBT_RECHECKS,'old active failures have a bounded exit recheck quota')
    for _,q in ipairs(f.fieldQuarantineLedger)do
        check(q.fields.bRenderCustomDepth.owned and q.fields.CustomDepthStencilValue.owned and q.fields.CustomDepthStencilWriteMask.owned)
        eq(q.fields.CustomDepthStencilValue.original,18);eq(q.fields.CustomDepthStencilValue.written,242)
    end
    f.active();local fresh=f.record(1,'second-flight-fresh-identity');check(f.backend:offerComponent(fresh,'skin'));fieldAssigned(f,1)
    eq(fresh.mesh.CustomDepthStencilValue,241);check(f.backend:stop('fresh second flight'));f.untilState('idle',120)
    eq(fresh.mesh.CustomDepthStencilValue,18);eq(#f.fieldQuarantineLedger,160);noNpcMaterialCalls(f)
end)
test('new nearby field coverage progresses before a streamed-out multi-root backlog drains',function()
    local f=fixture(true,true);f.active()
    for root=1,4 do for part=1,8 do check(f.backend:offerComponent(f.record(1,'departed-root-'..root),'clothing',1000))end end
    fieldAssigned(f,32)
    for root=1,4 do check(f.backend:retireRoot('departed-root-'..root,'fast flight left area'))end
    local native=f.record(1,'new-nearby-root')
    local fresh={mesh=native.mesh,ownership={identity=native.ownership.identity,owner=native.ownership.owner,root='new-nearby-discovery',path={}}}
    check(f.backend:offerComponent(fresh,'clothing',1));f.events={}
    for _=1,30 do if native.mesh.bRenderCustomDepth then break end;f.step()end
    check(native.mesh.bRenderCustomDepth,'new exact component must be armed without waiting for32 old releases')
    local releases=0;for _,event in ipairs(f.events)do if event.op=='componentFields'and event.args[3]=='release'then releases=releases+1 end end
    check(releases<=4,'streaming cleanup cannot monopolize foreground admission')
    check(f.backend:status().assignedSlots>=1);noNpcMaterialCalls(f)
    for _=1,500 do f.step()end
    for root=1,4 do eq(upvalue(f.backend.status,'g').byRoot['departed-root-'..root].state,'retired','cleanup still has a bounded fair lane')end
    check(f.backend:stop('nearby coverage exit'));f.untilState('idle',500)
end)

test('stable field audits share one slot after four fresh admissions while remaining fair',function()
    local f=fixture(true,true);f.active();local old={}
    for i=1,12 do old[i]=f.record(1,'audit-backlog-'..i);check(f.backend:offerComponent(old[i],'clothing',100))end
    fieldAssigned(f,12)
    for _,record in ipairs(old)do check(f.backend:auditComponent(record,'clothing',100))end
    local fresh={};for i=1,8 do fresh[i]=f.record(1,'fresh-body-'..i);check(f.backend:offerComponent(fresh[i],'skin',1))end
    f.events={};local newArms,audits=0,0
    for _=1,120 do
        if newArms==4 then break end;f.step()
        newArms,audits=0,0
        for _,event in ipairs(f.events)do if event.op=='componentFields'and event.args[3]=='arm'then
            if event.args[4]==241 then newArms=newArms+1 else audits=audits+1 end
        end end
    end
    eq(newArms,4);check(audits<=1,'unchanged audit backlog cannot consume one RPC for every fresh component')
    for _=1,400 do f.step()end
    eq(f.backend:status().pendingAudits,0,'finite audit queue still completes with new admission backlog')
    for _,record in ipairs(fresh)do eq(record.mesh.CustomDepthStencilValue,241)end
    check(f.backend:stop('audit fairness exit'));f.untilState('idle',1000);noNpcMaterialCalls(f)
end)
test('cached exact distance refresh is pure and reorders the next unstarted field job after fast travel',function()
    local f=fixture(true,true);f.active();local old,near=f.record(1,'prior-location'),f.record(1,'new-location')
    check(f.backend:offerComponent(old,'clothing',1));check(f.backend:offerComponent(near,'clothing',10000))
    local calls=#f.events
    check(f.backend:updateComponentDistance(old,10000,false));check(f.backend:updateComponentDistance(near,1,false));eq(#f.events,calls)
    check(not f.backend:updateComponentDistance(near,0/0,false));check(not f.backend:updateComponentDistance(near,-1,false))
    check(not f.backend:updateComponentDistance(near,1,1));check(not f.backend:updateComponentDistance(f.record(1,'unknown'),0,true))
    local alias=copy(near);alias.mesh=near.mesh;alias.ownership.identity.object=near.mesh;alias.ownership.owner.object=near.ownership.owner.object
    alias.ownership.identity.serial=alias.ownership.identity.serial+1
    check(not f.backend:updateComponentDistance(alias,0,true));eq(#f.events,calls)
    fieldAssigned(f,1);eq(near.mesh.CustomDepthStencilValue,242);eq(old.mesh.CustomDepthStencilValue,18)
    check(f.backend:stop('distance refresh stop'));check(not f.backend:updateComponentDistance(old,0,true));f.untilState('idle',1000)
end)
test('equal-distance visible core hints precede dense older details while oldest queued work remains fair',function()
    local f=fixture(true,true);f.active();local detail={}
    for i=1,9 do detail[i]=f.record(1,'dense-outfit');check(f.backend:offerComponent(detail[i],'clothing',1))end
    local core={};for i=1,5 do core[i]=f.record(1,'new-core-'..i);core[i].nativePriority=true;check(f.backend:offerComponent(core[i],'clothing',1))end
    local calls=#f.events;check(f.backend:updateComponentDistance(core[5],.5,true));eq(#f.events,calls)
    fieldAssigned(f,1);eq(core[5].mesh.CustomDepthStencilValue,242,'nearest fresh body goes before older same-NPC details')
    fieldAssigned(f,5);eq(detail[1].mesh.CustomDepthStencilValue,242,'the fixed oldest slot still admits ordinary clothing')
    check(f.backend:stop('visible core priority stop'));f.untilState('idle',1000);noNpcMaterialCalls(f)
end)

test('real-run v2: nearby clothing outranks far fresh core hints while the fifth oldest slot remains fair',function()
    local f=fixture(true,true);f.active();local far={}
    for index=1,9 do far[index]=f.record(1,'far-core-'..index);far[index].nativePriority=true;check(f.backend:offerComponent(far[index],'clothing',4000^2))end
    local near={};for index=1,5 do near[index]=f.record(1,'near-outfit');check(f.backend:offerComponent(near[index],'clothing',200^2))end
    fieldAssigned(f,1);eq(near[1].mesh.bRenderCustomDepth,true);eq(far[1].mesh.bRenderCustomDepth,false)
    fieldAssigned(f,5);eq(far[1].mesh.bRenderCustomDepth,true,'oldest far core still receives the fixed fifth selection')
    for index=1,4 do eq(near[index].mesh.bRenderCustomDepth,true)end
    check(f.backend:stop('distance-first fairness'));f.untilState('idle',1000)
end)

test('real-run v2: capture prefetch chooses the nearest same-root pending sibling without crossing source roots',function()
    local f=fixture(true,true);f.ready.componentFieldsBatch=true;f.ready.componentCaptureBatch=true;f.active()
    local first,far,near,foreign=f.record(1,'same-root'),f.record(1,'same-root'),f.record(1,'same-root'),f.record(1,'other-root')
    first.nativePriority=true;far.nativePriority=true
    local dfirst,dfar,dnear,dforeign=f.discovery(first),f.discovery(far),f.discovery(near),f.discovery(foreign)
    dfirst.nativePriority=true;dfar.nativePriority=true
    check(f.backend:offerComponent(dfirst,'clothing',1));check(f.backend:offerComponent(dfar,'clothing',1000))
    check(f.backend:offerComponent(dnear,'clothing',2));check(f.backend:offerComponent(dforeign,'clothing',1.5))
    for _=1,12 do f.step();if f.count('componentCaptureBatch')>0 then break end end
    local event;for _,row in ipairs(f.events)do if row.op=='componentCaptureBatch'then event=row;break end end
    check(event);local cohort=event.args[2];eq(#cohort,2);eq(cohort[1].component,first.mesh);eq(cohort[2].component,near.mesh)
    check(f.backend:stop('prefetch distance'));f.untilState('idle',1000)
end)
test('distance metadata cannot change a started capture continuation or its immutable discovery identity',function()
    local f=fixture(true,true);f.active();local native=f.record(1,'capture-unchanged')
    local row={mesh=native.mesh,ownership={identity=native.ownership.identity,owner=native.ownership.owner,root='capture-source',path={}}}
    check(f.backend:offerComponent(row,'skin',1));local g=upvalue(f.backend.status,'g')
    for _=1,10 do f.step();if g.records[1].started then break end end
    check(g.records[1].started);local calls=#f.events;local distance=g.records[1].distance
    check(not f.backend:updateComponentDistance(row,100,true));eq(#f.events,calls);eq(g.records[1].distance,distance)
    fieldAssigned(f,1);eq(native.mesh.CustomDepthStencilValue,241)
    check(f.backend:stop('started metadata stop'));f.untilState('idle',1000);noNpcMaterialCalls(f)
end)
test('verified field batching heats twelve same-NPC parts within half a modeled second',function()
    local f=fixture(true,true);f.ready.componentFieldsBatch=true;f.active();local rows={}
    for index=1,12 do
        rows[index]=f.record(1,'one-near-NPC');check(f.backend:offerComponent(f.discovery(rows[index]),'clothing',1))
    end
    f.events={};local completed
    for frame=1,24 do f.step(frame/30);if f.backend:status().assignedSlots==12 then completed=frame;break end end
    print('TRACE batch12 complete='..tostring(completed)..' assigned='..f.backend:status().assignedSlots..' captures='..f.count('componentCapture')..' batches='..f.count('componentFieldsBatch'))
    check(completed and completed<=15,'whole nearby outfit must not heat one isolated part per several rendered frames')
    eq(f.count('componentCapture'),12);check(f.count('componentFieldsBatch')>=4)
    eq(f.count('componentFields'),0);eq(f.count('componentCurrent'),0)
    for _,row in ipairs(rows)do eq(row.mesh.CustomDepthStencilValue,242)end
    print('TRACE injected12part nativecapture+batcharm complete_updates='..completed..' modeled30fps='..completed/30)
    check(f.backend:stop('batch outfit stop'));f.untilState('idle',30)
    for _,row in ipairs(rows)do eq(row.mesh.CustomDepthStencilValue,18)end
    eq(f.count('componentRetire'),0,'native exact batch retire receipt avoids another RPC')
    noNpcMaterialCalls(f)
end)

test('healthy255 exact field releases complete within two modeled seconds without dropping original leases',function()
    local f=fixture(true,true);f.ready.componentFieldsBatch=true;f.active();local rows={}
    for index=1,255 do rows[index]=f.record(1,'dense-NPC');check(f.backend:offerComponent(f.discovery(rows[index]),'skin',1))end
    fieldAssigned(f,255);check(f.backend:stop('large batch exit'));f.events={};local completed
    for frame=1,100 do f.step(frame/30+10);if f.backend:status().state=='idle'then completed=frame;break end end
    check(completed and completed<=60,'255 healthy releases plus compositor/holder closure must fit60scheduler updates')
    eq(f.count('componentFields'),0);eq(f.count('componentRetire'),0)
    for _,row in ipairs(rows)do eq(row.mesh.CustomDepthStencilValue,18);check(not row.mesh.bRenderCustomDepth)end
    check(f.backend:status().cleanupAcknowledged and not f.backend:status().detachedAcknowledged)
    print('TRACE injected255 healthycleanup complete_updates='..completed..' modeled30fps='..(completed/30)..' exact_batch_rpc='..f.count('componentFieldsBatch'))
    noNpcMaterialCalls(f)
end)

test('zero-consumption native batch deferral retains exact jobs and resumes without fictitious ownership',function()
    local f=fixture(true,true);f.ready.componentFieldsBatch=true;f.active();local rows={}
    for i=1,6 do rows[i]=f.record(1,'deferred-NPC');check(f.backend:offerComponent(rows[i],'clothing'))end
    f.batchDeferred=true;for _=1,20 do f.step()end
    eq(f.backend:status().assignedSlots,0)
    for _,row in ipairs(rows)do eq(row.mesh.CustomDepthStencilValue,18)end
    local g=upvalue(f.backend.status,'g')
    for _,entry in ipairs(g.records)do if entry.lease then check(not entry.lease.compoundOwned,'deferred tuple cannot claim native ownership')end end
    f.batchDeferred=false;fieldAssigned(f,6)
    check(f.backend:stop('deferred release'));f.batchDeferred=true;for _=1,5 do f.step()end
    check(f.backend:status().state~='idle');f.batchDeferred=false;f.untilState('idle',30)
    for _,row in ipairs(rows)do eq(row.mesh.CustomDepthStencilValue,18)end
end)

test('deep-path batch fallback keeps its pending job for exactly the ordinary guarded endpoint',function()
    local f=fixture(true,true);f.ready.componentFieldsBatch=true;f.active()
    local row=f.record(1,'fallback-NPC');local handle=row.ownership.nativeToken;f.batchFallback={[handle]=true}
    check(f.backend:offerComponent(row,'clothing'));fieldAssigned(f,1)
    eq(f.count('componentFields'),1);eq(row.mesh.CustomDepthStencilValue,242)
    check(f.backend:stop('fallback stop'));f.untilState('idle',40)
    eq(f.count('componentFields'),2);eq(row.mesh.CustomDepthStencilValue,18)
end)

test('cancellation inside a batch never sends a second ordinary request in the same callback',function()
    local f=fixture(true,true);f.ready.componentFieldsBatch=true;f.active();local rows={}
    for i=1,6 do rows[i]=f.record(1,'cancelled-NPC');check(f.backend:offerComponent(rows[i],'clothing'))end
    local stopped=false;f.fieldAfter=function(_,_,_,restoring)
        if not restoring and not stopped then stopped=true;check(f.backend:stop('stop inside batch writer'))end
    end
    for _=1,50 do f.step();if stopped then break end end
    check(stopped and f.backend:status().state~='active')
    f.fieldAfter=nil;f.untilState('idle',60)
    for _,row in ipairs(rows)do eq(row.mesh.CustomDepthStencilValue,18)end
    check(f.backend:status().cleanupAcknowledged)
end)

test('correlated Pending scheduling capability coalesces startup without a second preparation request',function()
    local f=fixture(true,true);f.ready.componentFieldsBatch=true
    f.beginReply={contract=Native.CONTRACT,status='Pending',step=1,scheduleBurst=2}
    f.prepareReply={contract=Native.CONTRACT,status='Pending',step=2,prepareOnly=false,scheduleBurst=2}
    local prepared=false
    f.hook=function(op)
        if op=='generationPrepare'then prepared=true
        elseif op=='generationBegin'and prepared then f.beginReply=nil end
    end
    check(f.backend:start(f.scope,3));f.step();eq(f.backend:status().state,'begin')
    local before=#f.events;f.step();local after=#f.events
    eq(after-before,2);eq(f.events[before+1].op,'generationPrepare');eq(f.events[before+2].op,'generationBegin')
    eq(f.count('materialCreateAndHold'),0,'the scheduling scalar itself grants no constructor or ready authority')
    f.untilState('armed',20);check(f.backend:activate());f.untilState('active',10)
    check(f.backend:stop('burst startup exit'));f.untilState('idle',20)

    local p=fixture(true,true);p.ready.componentFieldsBatch=true
    p.beginReply={contract=Native.CONTRACT,status='Pending',step=1,scheduleBurst=2}
    local progress=1
    p.hook=function(op)if op=='generationPrepare'then progress=progress+1;p.prepareReply={contract=Native.CONTRACT,status='Pending',step=progress,prepareOnly=true,scheduleBurst=2}end end
    check(p.backend:start(p.scope,3))
    for _=1,12 do
        local first=#p.events;p.step();local prepares=0
        for index=first+1,#p.events do if p.events[index].op=='generationPrepare'then prepares=prepares+1 end end
        check(prepares<=1,'one aggregate140k/16ms preparation request per existing EngineTick')
    end
    eq(p.count('materialCreateAndHold'),0);check(not p.backend:status().active)
    check(p.backend:stop('cancel still cold'));p.untilState('idle',30)
end)

test('wrong Pending burst scalar never enables extra scheduling or readiness',function()
    for _,scalar in ipairs({true,1,3,'2'})do
        local f=fixture(true,true);f.beginReply={contract=Native.CONTRACT,status='Pending',step=1,scheduleBurst=scalar}
        check(f.backend:start(f.scope,3));for _=1,10 do f.step()end
        eq(f.count('materialCreateAndHold'),0);check(not f.backend:status().active)
        check(not upvalue(f.backend.status,'g').scheduleBurst)
        check(f.backend:stop('wrong burst cleanup'));f.untilState('idle',30)
    end
end)

test('refresh-flight: queued nearby rearm is ordinary fair work while departed roots still restore',function()
    local f=fixture(true,true);f.active()
    for root=1,4 do for part=1,8 do check(f.backend:offerComponent(f.record(1,'audit-departed-'..root),'clothing',1000))end end
    local live=f.record(1,'audit-still-live');check(f.backend:offerComponent(live,'clothing',1));fieldAssigned(f,33)
    for root=1,4 do check(f.backend:retireRoot('audit-departed-'..root,'old area departed'))end
    live.mesh.bRenderCustomDepth=false;live.mesh.CustomDepthStencilValue=0
    check(f.backend:auditComponent(live,'clothing',1));f.events={}
    for _=1,20 do if live.mesh.bRenderCustomDepth then break end;f.step()end
    check(live.mesh.bRenderCustomDepth and live.mesh.CustomDepthStencilValue==242,'nearby existing physical tuple must rearm before old-area cleanup drains')
    local releases=0;for _,event in ipairs(f.events)do if event.op=='componentFields'and event.args[3]=='release'then releases=releases+1 end end
    check(releases<=4,'queued audit cannot wait behind32 departed renderers')
    check(f.backend:stop('queued audit exit'));f.untilState('idle',1000);noNpcMaterialCalls(f)
end)
test('refresh-flight: independent NPC bodies share the same bounded private field batch',function()
    local f=fixture(true,true);f.ready.componentFieldsBatch=true;f.active();local rows={}
    for index=1,3 do rows[index]=f.record(1,'new-body-root-'..index);check(f.backend:offerComponent(f.discovery(rows[index]),'clothing',index))end
    f.events={};fieldAssigned(f,3)
    eq(f.count('componentFieldsBatch'),1,'one exact native batch can prove all3 different NPC roots')
    eq(f.count('componentFields'),0,'no artificial source-root split for private field-only leases')
    for _,row in ipairs(rows)do eq(row.mesh.CustomDepthStencilValue,242)end
    check(f.backend:stop('independent NPC exit'));f.untilState('idle',30);noNpcMaterialCalls(f)
end)
test('refresh-flight: active audit cohorts rearm externally reset tuples through bounded native batches',function()
    local f=fixture(true,true);f.ready.componentFieldsBatch=true;f.active();local rows={}
    for index=1,6 do rows[index]=f.record(1,'live-audit-root-'..index);check(f.backend:offerComponent(f.discovery(rows[index]),'clothing',index))end
    fieldAssigned(f,6)
    for _,row in ipairs(rows)do row.mesh.bRenderCustomDepth=false;row.mesh.CustomDepthStencilValue=0;check(f.backend:auditComponent(f.discovery(row),'clothing',1))end
    f.events={};fieldAssigned(f,6)
    eq(f.count('componentFieldsBatch'),2,'six already captured live parts rearm via2 native batch calls')
    eq(f.count('componentFields'),0);eq(f.count('componentCapture'),0,'current exact audits never recapture or borrow new identities')
    for _,row in ipairs(rows)do check(row.mesh.bRenderCustomDepth);eq(row.mesh.CustomDepthStencilValue,242)end
    check(f.backend:stop('reset audit exit'));f.untilState('idle',30)
    for _,row in ipairs(rows)do eq(row.mesh.bRenderCustomDepth,false);eq(row.mesh.CustomDepthStencilValue,0,'foreign reset becomes exact restored baseline')end
    noNpcMaterialCalls(f)
end)
test('refresh-flight: failed batch lease stays isolated from independently proved NPC peers',function()
    local f=fixture(true,true);f.ready.componentFieldsBatch=true;f.active();local rows={}
    for index=1,3 do rows[index]=f.record(1,'isolated-batch-root-'..index);check(f.backend:offerComponent(f.discovery(rows[index]),'clothing',index))end
    local rejected=false;f.batchReply=function(result,action)
        if action=='arm'and not rejected then rejected=true;local item=result.items[1];item.ok=false;item.reason='one exact tuple lost its witness';item.owned=7 end
        return result
    end
    fieldAssigned(f,2);local generation=upvalue(f.backend.status,'g')
    check(rejected and not generation.fieldManager.poisoned,'an uncertain exact lease never poisons the shared field manager')
    for index=2,3 do
        local entry=generation.entriesByLease[generation.records[index].lease]
        check(not entry.lease.poisoned and not entry.lease.token.ordinaryRevoked,'healthy unrelated positive-ID leases retain only their own authority')
        rows[index].mesh.bRenderCustomDepth=false;check(f.backend:auditComponent(f.discovery(rows[index]),'clothing',1))
    end
    fieldAssigned(f,2);check(rows[2].mesh.bRenderCustomDepth and rows[3].mesh.bRenderCustomDepth)
    check(f.backend:stop('isolated tuple failure exit'));f.untilState('idle',120)
    for _,row in ipairs(rows)do eq(row.mesh.CustomDepthStencilValue,18)end;noNpcMaterialCalls(f)
end)
test('refresh-flight: slow first active RPC retains the exact second request until next pump',function()
    local f=fixture(true,true);f.ready.componentFieldsBatch=true;f.active();local rows={}
    for index=1,3 do rows[index]=f.record(1,'soft-burst-root-'..index);check(f.backend:offerComponent(f.discovery(rows[index]),'clothing',index))end
    f.events={};f.hook=function()f.clock=f.clock+Backend.ACTIVE_SECOND_RPC_SECONDS+.001 end
    f.step();eq(#f.events,1,'an already slow active RPC cannot stack another native call in the same callback')
    local pending=upvalue(f.backend.status,'pending');check(pending and pending.request,'next exact yielded request remains queued')
    local op,args=pending.request[2],pending.request[3];local first=#f.events+1
    f.step();eq(#f.events-first+1,1,'each slow active pump keeps a bounded single entered call')
    eq(f.events[first].op,op);for index=1,args.n do eq(f.events[first].args[index],args[index],'next pump resumes the same exact request')end
    f.hook=nil;fieldAssigned(f,3);eq(f.count('componentCapture'),3,'no duplicated capture or synthetic renewed authority')
    check(f.backend:stop('soft active burst exit'));f.untilState('idle',120);noNpcMaterialCalls(f)
end)
test('refresh-flight: audit admission reports retryable queue pressure without extra native calls',function()
    local f=fixture(true,true);f.active();local row=f.record(1,'audit-admission-reason');check(f.backend:offerComponent(row,'clothing'));fieldAssigned(f,1)
    local before=#f.events;local queued,why=f.backend:auditComponent(row,'clothing',1);check(queued);eq(why,'queued')
    local duplicate,reason=f.backend:auditComponent(row,'clothing',1);check(not duplicate);eq(reason,'already queued');eq(#f.events,before)
    fieldAssigned(f,1);check(f.backend:retireComponent(row,'actual explicit retirement'))
    before=#f.events;local admitted,retiring=f.backend:auditComponent(row,'clothing',1);check(not admitted);eq(retiring,'component retiring');eq(#f.events,before)
    check(f.backend:stop('audit reasons exit'));f.untilState('idle',120);noNpcMaterialCalls(f)
end)

local function collidedDebt(retryable)
    local f=fixture(true,true);f.ready.componentFieldsBatch=true;f.active()
    local native=f.record(1,'old-address-root');check(f.backend:offerComponent(f.discovery(native),'clothing',1));fieldAssigned(f,1)
    local old=upvalue(f.backend.status,'g').records[1]
    -- Retryable pending-kill proof is the guarded individual lane; the
    -- bounded fast release endpoint explicitly falls back before any intent.
    f.batchFallback={[native.ownership.nativeToken]=true}
    f.rpcReplies={componentFields=table.pack({ok=false,reason='Identity9 unchanged old weak slot',owned=7,retryable=retryable})}
    check(f.backend:retireComponent(f.discovery(native),'old component left'))
    for _=1,120 do if old.componentDebt and not f.backend:status().logicalPhasePending then break end;f.step(0)end
    check(old.componentDebt and old.lease.compoundIntent)
    local fresh=f.record(1,'new-address-root');f.proofs[fresh.ownership.nativeToken]=nil
    fresh.mesh.address=native.mesh.address;fresh.mesh.serial=native.mesh.serial+1000
    fresh.ownership.identity=f.identity(fresh.mesh);fresh.ownership.nativeToken='different-native-component-handle'
    f.proofs[fresh.ownership.nativeToken]=fresh.ownership
    return f,native,old,fresh
end

test('real-run: a fresh address collision prioritizes only old exact retryable restoration before fresh capture',function()
    local f,native,old,fresh=collidedDebt(true);local calls=#f.events
    check(not f.backend:offerComponent(f.discovery(fresh),'clothing',1));eq(#f.events,calls)
    check(old.debtRetryQueued and old.lease.compoundIntent);eq(f.backend:status().collisionRestorePriorities,1)
    check(not f.backend:offerComponent(f.discovery(fresh),'clothing',1));eq(old.activeDebtRetries,1,'duplicate discovery cannot expand retry attempts')
    local token=native.ownership.nativeToken
    f.hook=function(op,_,handle,action)
        if op=='componentFields'and handle==token and action=='release'then
            for _,field in pairs(f.tupleNative[token])do field.owned=false end
            f.nativeReleased[token]=true
            f.rpcReplies.componentFields=table.pack({ok=false,reason='native exact old weak slot extinct',owned=0})
        else f.rpcReplies.componentFields=nil end
    end
    for _=1,120 do if old.closed and not f.backend:status().logicalPhasePending then break end;f.step(0)end
    check(old.closed and old.lease.token.retired)
    local captures=f.count('componentCapture');check(f.backend:offerComponent(f.discovery(fresh),'clothing',1));fieldAssigned(f,1)
    eq(f.count('componentCapture'),captures+1,'positive native recapture remains mandatory')
end)

test('real-run: nonretryable or exhausted address debt cannot be revived by fresh discovery',function()
    for _,fault in ipairs({'nonretryable','exhausted'})do
        local f,_,old,fresh=collidedDebt(fault~='nonretryable')
        if fault=='exhausted'then old.activeDebtRetries=Backend.MAX_ACTIVE_RELEASE_RETRIES end
        local calls=#f.events;check(not f.backend:offerComponent(f.discovery(fresh),'skin',1));eq(#f.events,calls)
        check(not old.debtRetryQueued and old.lease.compoundIntent);eq(f.backend:status().collisionRestorePriorities,0)
    end
end)

test('real-run: collision priority waits for an entered logical phase before moving a cleanup cursor',function()
    local f,_,old,fresh=collidedDebt(true);local other=f.record(1,'unrelated-fresh-root')
    check(f.backend:offerComponent(f.discovery(other),'skin',1))
    f.hook=function(op)if op=='componentCapture'then f.clock=f.clock+.005 end end
    for _=1,20 do f.step(0);if f.backend:status().logicalPhasePending then break end end
    check(f.backend:status().logicalPhasePending,'fixture must retain the exact second native request')
    local g=upvalue(f.backend.status,'g');local head,queued=g.componentCleanupHead,#g.componentCleanup
    local operation=f.backend:status().pendingOperation
    check(not f.backend:offerComponent(f.discovery(fresh),'clothing',1))
    check(old.collisionRetryRequested and not old.debtRetryQueued)
    eq(g.componentCleanupHead,head);eq(#g.componentCleanup,queued);eq(f.backend:status().pendingOperation,operation)
    f.hook=nil
    for _=1,30 do f.step(0);if f.backend:status().collisionRestorePriorities>0 then break end end
    eq(f.backend:status().collisionRestorePriorities,1);check(old.lease.compoundIntent,'retry failure still retains old ownership')
end)

print('PASS '..passed..' thermal backend integration contracts (injected only; no native target execution)')
