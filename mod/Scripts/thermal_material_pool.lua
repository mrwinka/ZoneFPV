-- Bounded production Lua bookkeeping; native port verifies holder/root/array access.
-- retain/release are scheduler phases: at most ONE exact-cell transaction.
-- Port transact must compare immediately before setter + read back afterwards;
-- clear receives canonical identity only, never a saved material UObject.
-- Hold MUST also freshly verify value.object identity/serial inside that SAME
-- transaction: an earlier capture alone cannot authorize a later native write.
local M={CAPACITY=2177,MAX_OWNERS=128,MAX_CLEANUP_ATTEMPTS=2}
local ranges={original={1,2048},tier={2049,2176},pp={2177,2177}}
local holderClass='/ZoneFPVThermal/Thermal/BP_ThermalRetentionHolder.BP_ThermalRetentionHolder_C'
local function integer(v,a,b)return type(v)=='number'and v==v and v%1==0 and v>=a and v<=b end
local function text(v,n)return type(v)=='string'and #v>0 and #v<=n end
local function identity(v)
    if type(v)~='table'then return nil end
    local a,c,n,s=rawget(v,'address'),rawget(v,'class'),rawget(v,'name'),rawget(v,'serial')
    if not integer(a,1,9007199254740991)or not integer(c,1,9007199254740991)
        or not integer(s,1,9007199254740991)or not text(n,256)then return nil end
    return {address=a,class=c,name=n,serial=s}
end
local function sameID(a,b)return a and b and a.address==b.address and a.class==b.class and a.name==b.name and a.serial==b.serial end
local function descriptor(v)
    if type(v)~='table'or not text(rawget(v,'key'),128)then return nil end
    local id=identity(rawget(v,'identity'));if not id then return nil end
    return {key=rawget(v,'key'),identity=id}
end
local function same(a,b)return a==nil and b==nil or a and b and a.key==b.key and sameID(a.identity,b.identity)end
local function proof(v)
    if type(v)~='table'or rawget(v,'verified')~=true or rawget(v,'current')~=true
        or rawget(v,'private')~=true or rawget(v,'rootOwned')~=true or rawget(v,'transient')~=true
        or rawget(v,'schema')~=1 or rawget(v,'capacity')~=M.CAPACITY
        or rawget(v,'holderClass')~=holderClass or rawget(v,'property')~='RetainedMaterials'
        or rawget(v,'arrayClass')~='FArrayProperty'or rawget(v,'innerClass')~='/Script/Engine.MaterialInterface'then return nil end
    local result={identity=identity(rawget(v,'identity'))};if not result.identity then return nil end
    for _,key in ipairs({'holderKey','generation','rootLease'})do
        if not text(rawget(v,key),128)then return nil end;result[key]=rawget(v,key)
    end
    return result
end
local function sameProof(a,b)
    return a and b and a.holderKey==b.holderKey and a.generation==b.generation
        and a.rootLease==b.rootLease and sameID(a.identity,b.identity)
end
local function tokenCopy(v)
    return {holderKey=v.holderKey,generation=v.generation,rootLease=v.rootLease,identity=identity(v.identity)}
end
function M.specification()
    return {holderClass=holderClass,property='RetainedMaterials',capacity=M.CAPACITY,
        original={1,2048},tier={2049,2176},pp={2177,2177},luaIndices='one-based',cleanupAttempts=2}
end
function M.new(port)
    local available=type(port)=='table'and port.trusted==true
    for _,name in ipairs({'snapshot','capture','transact'})do available=available and type(port[name])=='function'end
    -- Capture the private port contract once; no metadata callback follows a clear ACK.
    local closedClearAcknowledgements=available and rawget(port,'closedClearAcknowledgements')==true
    local self={}
    local owners,claims,cells,byKey,byAddress={},{},{},{},{}
    local ownerHead,ownerTail,debtHead,debtTail
    local busy,poisoned,bound=false,false,nil
    local faulted,fault=false,nil
    local ownerCount,claimCount,cellCount,ownerSerial=0,0,0,0
    local states={intent=0,held=0,debt=0,quarantined=0}
    local roleClaims={original=0,tier=0,pp=0}
    local slots={};for role,r in pairs(ranges)do slots[role]={next=r[1],free={}}end
    local transactions,cleanupCalls,steps,peakClaims,peakCells=0,0,0,0,0
    local reason
    local function poison(why)
        poisoned=true;reason=why;faulted=true
        fault=fault or{reason=why,holderGeneration=bound and bound.generation or nil}
    end
    local function faultEntry(entry,why)
        faulted=true;entry.invalid=true
        fault=fault or{reason=why,index=entry.index,holderGeneration=entry.proof.generation}
    end
    local function guard()
        if not available or poisoned then return nil,'unavailable or poisoned'end
        local ok,value=pcall(port.snapshot)
        local current=ok and proof(value)or nil
        if not current then return nil,'holder not current/proven'end
        if bound and not sameProof(bound,current)then poison('holder generation/root lease changed');return nil,reason end
        bound=bound or current;return current
    end
    local function setState(entry,state)
        if entry.state then states[entry.state]=states[entry.state]-1 end
        entry.state=state;if state then states[state]=states[state]+1 end
    end
    local function enqueueDebt(entry)
        if entry.queued or entry.state=='quarantined'then return end
        entry.queued=true;entry.debtPrev=debtTail;entry.debtNext=nil
        if debtTail then debtTail.debtNext=entry else debtHead=entry end;debtTail=entry
    end
    local function removeDebt(entry)
        if not entry.queued then return end
        if entry.debtPrev then entry.debtPrev.debtNext=entry.debtNext else debtHead=entry.debtNext end
        if entry.debtNext then entry.debtNext.debtPrev=entry.debtPrev else debtTail=entry.debtPrev end
        entry.queued=nil;entry.debtPrev=nil;entry.debtNext=nil
    end
    local function quarantine(entry,why)
        removeDebt(entry);setState(entry,'quarantined');entry.reason=why;faultEntry(entry,why)
    end
    local function free(entry)
        removeDebt(entry);setState(entry,nil);cells[entry.index]=nil
        if byKey[entry.descriptor.key]==entry then byKey[entry.descriptor.key]=nil end
        if byAddress[entry.descriptor.identity.address]==entry then byAddress[entry.descriptor.identity.address]=nil end
        local list=slots[entry.role].free;list[#list+1]=entry.index;cellCount=cellCount-1
    end
    local function retireOwner(owner)
        if not owner.abandoned or owner.count~=0 then return end
        if owner.queued then
            if owner.queuePrev then owner.queuePrev.queueNext=owner.queueNext else ownerHead=owner.queueNext end
            if owner.queueNext then owner.queueNext.queuePrev=owner.queuePrev else ownerTail=owner.queuePrev end
        end
        owners[owner.handle]=nil;ownerCount=ownerCount-1
        owner.label=nil;owner.queuePrev=nil;owner.queueNext=nil;owner.queued=nil
    end
    local function removeClaim(claim)
        local owner=claim.owner
        if claim.prev then claim.prev.next=claim.next else owner.head=claim.next end
        if claim.next then claim.next.prev=claim.prev else owner.tail=claim.prev end
        owner.count=owner.count-1;claims[claim.handle]=nil;claimCount=claimCount-1
        roleClaims[claim.role]=roleClaims[claim.role]-1;retireOwner(owner)
    end
    local function allocate(role)
        local state=slots[role];local index=table.remove(state.free)
        if index then return index end
        if state.next>ranges[role][2]then return nil end
        index=state.next;state.next=index+1;return index
    end
    local function transaction(entry,operation,value)
        local current,why=guard();if not current then return nil,why end
        if not sameProof(entry.proof,current)then poison('entry holder generation changed');return nil,reason end
        local packet=value and{key=value.key,identity=identity(value.identity),object=value.object}or nil
        transactions=transactions+1
        if operation=='clear'then entry.attempts=entry.attempts+1;cleanupCalls=cleanupCalls+1 end
        local ok,result=pcall(port.transact,tokenCopy(current),entry.index,operation,descriptor(entry.descriptor),packet,entry.nativeTicket)
        -- NativePort delivers a clear only after its exact ticket/cell readback,
        -- Host and selected-view closure. That completed acknowledgement frees
        -- bookkeeping; a later snapshot cannot revoke the already cleared cell.
        -- Generic ports and every incomplete/uncertain result keep the postcheck.
        local closedClear=operation=='clear'and closedClearAcknowledgements
            and ok and type(result)=='table'and rawget(result,'index')==entry.index
            and rawget(result,'readback')==true and rawget(result,'matched')==true
            and type(rawget(result,'writeAttempted'))=='boolean'and rawget(result,'setterOK')==true
            and sameProof(proof(rawget(result,'proof')),entry.proof)
            and text(rawget(result,'nativeTicket'),128)and rawget(result,'nativeTicket')==entry.nativeTicket
            and rawget(result,'after')==nil
            and(rawget(result,'before')==nil or same(descriptor(rawget(result,'before')),entry.descriptor))
        if not closedClear then
            local after,afterWhy=guard();if not after then return nil,afterWhy end
        end
        if not ok or type(result)~='table'or rawget(result,'index')~=entry.index
            or rawget(result,'readback')~=true or not sameProof(proof(rawget(result,'proof')),entry.proof)
            or type(rawget(result,'matched'))~='boolean'or type(rawget(result,'writeAttempted'))~='boolean'
            or type(rawget(result,'setterOK'))~='boolean'then return nil,'transaction/readback uncertain'end
        local before=rawget(result,'before');local final=rawget(result,'after')
        local a,b=before~=nil and descriptor(before)or nil,final~=nil and descriptor(final)or nil
        if before~=nil and not a or final~=nil and not b then return nil,'cell identity uncertain'end
        local ticket=rawget(result,'nativeTicket')
        if ticket~=nil and not text(ticket,128)or entry.nativeTicket and ticket~=entry.nativeTicket then return nil,'native acquisition ticket changed'end
        if operation=='hold'and ticket and result.matched and result.writeAttempted and result.setterOK
            and before==nil and same(b,entry.descriptor)then entry.nativeTicket=ticket end
        return {before=a,after=b,matched=result.matched,writeAttempted=result.writeAttempted,setterOK=result.setterOK}
    end
    local function clear(entry)
        if entry.refs~=0 then return false,'still referenced'end
        if entry.state=='quarantined'then return false,'quarantined'end
        if entry.attempts>=M.MAX_CLEANUP_ATTEMPTS then quarantine(entry,'cleanup exhausted');return false,'quarantined'end
        -- A missing current context consumes no cell transaction/attempt.
        local current,why=guard()
        if not current then
            if poisoned then quarantine(entry,why)else enqueueDebt(entry)end
            return false,why
        end
        local result,problem=transaction(entry,'clear',nil)
        if poisoned then quarantine(entry,problem or reason);return false,problem or reason end
        if result and result.matched and result.setterOK and result.after==nil
            and(result.before==nil or same(result.before,entry.descriptor))then free(entry);return true end
        if result and not result.matched and not result.writeAttempted and result.before~=nil
            and same(result.before,result.after)and not same(result.before,entry.descriptor)then
            quarantine(entry,'foreign cell preserved');return false,'foreign cell'
        end
        setState(entry,'debt')
        if entry.attempts>=M.MAX_CLEANUP_ATTEMPTS then quarantine(entry,problem or 'cleanup/readback uncertain')else enqueueDebt(entry)end
        return false,problem or 'cleanup debt'
    end
    local function verifyEntry(entry)
        local verified,problem=transaction(entry,'verify',nil)
        if not verified or not verified.matched or verified.writeAttempted or not verified.setterOK
            or not same(verified.before,entry.descriptor)or not same(verified.after,entry.descriptor)then
            faultEntry(entry,problem or 'shared hold no longer proven')
            if verified and not verified.matched and not verified.writeAttempted and verified.before~=nil
                and same(verified.before,verified.after)then quarantine(entry,'foreign shared cell preserved')end
            return false,problem or 'shared hold no longer proven'
        end
        return true
    end
    local function retain(ownerHandle,material,role)
        local owner=owners[ownerHandle];local range=ranges[role]
        if not owner or owner.abandoned or not range then return nil,false,'owner or role'end
        if roleClaims[role]>=range[2]-range[1]+1 then return nil,false,'claim cap'end
        local handle={};local claim={handle=handle,owner=owner,role=role,state='failed'}
        claims[handle]=claim;claim.prev=owner.tail
        if owner.tail then owner.tail.next=claim else owner.head=claim end;owner.tail=claim;owner.count=owner.count+1
        claimCount=claimCount+1;roleClaims[role]=roleClaims[role]+1;peakClaims=math.max(peakClaims,claimCount)
        if faulted then return handle,false,'retention fault latched'end
        local current,why=guard();if not current then return handle,false,why end
        local ok,captured=pcall(port.capture,material)
        local value=ok and descriptor(captured)or nil
        if not value or rawget(captured,'object')==nil then return handle,false,'material capture'end
        current,why=guard();if not current or owner.abandoned then return handle,false,why or 'owner abandoned'end
        local entry=byKey[value.key];local atAddress=byAddress[value.identity.address]
        if entry and not same(entry.descriptor,value)or atAddress and not same(atAddress.descriptor,value)then
            return handle,false,'canonical identity conflict'
        end
        if entry then
            if entry.role~=role or entry.state~='held'then return handle,false,'role conflict or retention debt'end
            local verified,problem=verifyEntry(entry);if not verified then return handle,false,problem end
            if owner.abandoned then return handle,false,'owner abandoned'end
            entry.refs=entry.refs+1;claim.entry=entry;claim.state='held';return handle,true
        end
        local index=allocate(role);if not index then return handle,false,'cell cap'end
        entry={index=index,role=role,descriptor=value,proof=current,refs=0,attempts=0}
        cells[index]=entry;byKey[value.key]=entry;byAddress[value.identity.address]=entry
        cellCount=cellCount+1;peakCells=math.max(peakCells,cellCount);setState(entry,'intent')
        claim.state='intent';claim.entry=entry -- Ownership exists BEFORE setter.
        local packet={key=value.key,identity=value.identity,object=rawget(captured,'object')}
        local result,problem=transaction(entry,'hold',packet)
        if result and result.matched and result.writeAttempted and result.setterOK and result.before==nil
            and same(result.after,value)and not owner.abandoned then
            setState(entry,'held');entry.refs=1;claim.entry=entry;claim.state='held';return handle,true
        end
        claim.state='failed';claim.entry=nil;setState(entry,'debt')
        if result and not result.matched and not result.writeAttempted and result.before~=nil
            and same(result.before,result.after)then quarantine(entry,'foreign cell preserved')else enqueueDebt(entry)end
        return handle,false,problem or(owner.abandoned and 'owner abandoned'or 'hold not verified')
    end
    local function release(handle)
        local claim=claims[handle];if not claim then return false,'unknown/released claim'end
        local entry=claim.entry;local held=claim.state=='held';removeClaim(claim)
        if not held then return true,'failed attempt retired without refcount debit'end
        entry.refs=entry.refs-1
        if entry.refs>0 then return true,'shared reference remains'end
        if entry.state~='quarantined'then setState(entry,'debt')end;return clear(entry)
    end
    local function create(ownerHandle,spec)
        local owner=owners[ownerHandle]
        if not owner or owner.abandoned or type(spec)~='table'then return nil,false,'owner or specification'end
        local role=spec.kind=='compositor'and 'pp'or spec.kind=='encoder'and 'tier'or nil
        local tiers={skin=true,clothing=true,gear=true,metal=true}
        if not role or role=='tier'and not tiers[spec.tier]or role=='pp'and(spec.tier~=nil or spec.rootToken~=nil)
            or spec.rootToken~=nil and not text(spec.rootToken,128)then return nil,false,'typed specification'end
        for k in pairs(spec)do if k~='kind'and k~='tier'and k~='rootToken'then return nil,false,'extra specification field'end end
        if not available or faulted or type(port.createAndHold)~='function'then return nil,false,'coarse creation unavailable'end
        local range=ranges[role]
        if roleClaims[role]>=range[2]-range[1]+1 then return nil,false,'claim cap'end
        local current,why=guard();if not current then return nil,false,why end
        local index=allocate(role);if not index then return nil,false,'cell cap'end
        -- Reserve both the exact cell and acquisition claim BEFORE construction.
        -- Native MUST construct, capture and hold in ONE private HostCall. No
        -- capture token/epoch or fresh unretained MID may cross Lua output.
        local handle={};local claim={handle=handle,owner=owner,role=role,state='intent'}
        claims[handle]=claim;claim.prev=owner.tail
        if owner.tail then owner.tail.next=claim else owner.head=claim end;owner.tail=claim
        owner.count=owner.count+1;claimCount=claimCount+1;roleClaims[role]=roleClaims[role]+1
        peakClaims=math.max(peakClaims,claimCount)
        local entry={index=index,role=role,proof=current,refs=0,attempts=0}
        cells[index]=entry;cellCount=cellCount+1;peakCells=math.max(peakCells,cellCount)
        setState(entry,'intent');claim.entry=entry;transactions=transactions+1
        local ok,result=pcall(port.createAndHold,tokenCopy(current),index,{kind=spec.kind,tier=spec.tier,rootToken=spec.rootToken})
        local after=guard()
        if ok and role=='pp'and index==2177 and type(result)=='table'and result.status=='Deferred'
            and result.index==2177 and result.allocationAttempted==false and result.created==nil and result.nativeTicket==nil
            and result.writeAttempted==nil and after and sameProof(after,current)and not owner.abandoned then
            -- Correlated native pre-constructor denial. Only local reserved
            -- bookkeeping exists; no UObject/holder write is claimed undone.
            removeClaim(claim);setState(entry,nil);cells[index]=nil
            slots[role].free[#slots[role].free+1]=index;cellCount=cellCount-1
            return nil,false,'bounded allocation deferred'
        end
        local value=ok and type(result)=='table'and descriptor(rawget(result,'after'))or nil
        local object=ok and type(result)=='table'and rawget(result,'object')or nil
        if after and sameProof(after,current)and not owner.abandoned and value and object~=nil
            and result.index==index and result.created==true and result.readback==true
            and result.matched==true and result.writeAttempted==true and result.setterOK==true
            and result.before==nil and sameProof(proof(result.proof),current)
            and(result.nativeTicket==nil or text(result.nativeTicket,128))
            and not byKey[value.key]and not byAddress[value.identity.address]then
            entry.descriptor=value;entry.nativeTicket=result.nativeTicket;entry.refs=1;byKey[value.key]=entry;byAddress[value.identity.address]=entry
            claim.state='held';setState(entry,'held')
            return handle,true,nil,{object=object,descriptor=descriptor(value)}
        end
        claim.state='failed';claim.entry=nil
        -- Unknown construction is NEVER retried or cleared with a guessed
        -- descriptor. Native owns its ambiguous-construction debt; this cell
        -- remains quarantined and consumes capacity for this process pool.
        quarantine(entry,'coarse construction/hold uncertain')
        return handle,false,'coarse construction/hold uncertain'
    end
    local function run(kind,fn,...)
        if busy then if kind=='retain'then return nil,false,'reentrant'end;return false,'reentrant'end
        busy=true;local ok,a,b,c,d=pcall(fn,...);busy=false
        if not ok then poison('Lua transaction failed');if kind=='retain'then return nil,false,'Lua transaction failed'end;return false,'Lua transaction failed'end
        return a,b,c,d
    end
    function self:newOwner(label)
        if busy or not text(label,128)or ownerCount>=M.MAX_OWNERS or ownerSerial>=9007199254740991 then return nil,'owner cap or label'end
        ownerSerial=ownerSerial+1;local handle={};owners[handle]={handle=handle,label=label,count=0,serial=ownerSerial}
        ownerCount=ownerCount+1;return handle
    end
    function self:retain(owner,material,role)return run('retain',retain,owner,material,role)end
    function self:create(owner,spec)return run('retain',create,owner,spec)end
    function self:release(claim)return run('release',release,claim)end
    function self:verify(handle)
        return run('verify',function()
            local claim=claims[handle]
            if not claim or claim.state~='held'or claim.owner.abandoned or poisoned or faulted then return false,'inactive'end
            local ok,why=verifyEntry(claim.entry)
            if claim.owner.abandoned or poisoned or faulted then return false,why or 'inactive after verify'end
            return ok,why
        end)
    end
    function self:abandon(handle)
        local owner=owners[handle];if not owner or owner.abandoned then return false end
        owner.abandoned=true
        if owner.count==0 then retireOwner(owner);return true end
        owner.queued=true;owner.queuePrev=ownerTail
        if ownerTail then ownerTail.queueNext=owner else ownerHead=owner end;ownerTail=owner
        return true -- O(1), PURE LUA. No port authority/material/world calls.
    end
    function self:step()
        return run('step',function()
            steps=steps+1
            if ownerHead then return release(ownerHead.head.handle)end
            if debtHead then local entry=debtHead;removeDebt(entry);return clear(entry)end
            return false,'empty'
        end)
    end
    function self:status(handle)
        local claim=claims[handle];if not claim then return nil end
        return {state=claim.state,role=claim.role,index=claim.entry and claim.entry.index or nil,
            ready=available==true and not poisoned and not faulted and not claim.owner.abandoned
                and claim.state=='held'and not claim.entry.invalid and claim.entry.state=='held'}
    end
    function self:binding(handle)
        -- Cached exact cell/descriptor CANDIDATE, never a fresh native proof or
        -- CaptureToken. A coarse setter must renew this inside its own Call.
        local claim=claims[handle]
        if not claim or claim.state~='held'or claim.owner.abandoned or not claim.entry
            or claim.entry.invalid or claim.entry.state~='held'then return nil end
        return {proof=tokenCopy(claim.entry.proof),index=claim.entry.index,role=claim.role,
            descriptor=descriptor(claim.entry.descriptor),nativeTicket=claim.entry.nativeTicket}
    end
    function self:takeFault()local value=fault;fault=nil;return value end
    function self:stats()
        return {available=available==true,poisoned=poisoned,faulted=faulted,reason=reason,owners=ownerCount,claims=claimCount,cells=cellCount,
            intent=states.intent,held=states.held,debt=states.debt,quarantined=states.quarantined,
            transactions=transactions,cleanupCalls=cleanupCalls,steps=steps,peakClaims=peakClaims,peakCells=peakCells,
            originalClaims=roleClaims.original,tierClaims=roleClaims.tier,ppClaims=roleClaims.pp}
    end
    return self
end
return M
