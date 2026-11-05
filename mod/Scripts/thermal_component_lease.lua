-- Bounded production exact-acquisition-ticket transactions. Exactly one stencil tuple is
-- captured/owned per component; material baselines and pins remain per slot.
-- step(lease) never scans other components or all of this component's slots.
local M={MAX_COMPONENTS=512,MAX_SLOTS=128,MAX_SLOT_RECORDS=2048,MAX_RETAINED=2048,MAX_ENCODERS=128}
local fields={'CustomDepthStencilWriteMask','CustomDepthStencilValue','bRenderCustomDepth'}
local function slotIndex(n)return type(n)=='number'and n==n and n%1==0 and n>=0 and n<M.MAX_SLOTS end
function M.new(adapter,options)
    assert(type(options)=='table'and options.root and options.generation,'explicit root/generation required')
    local self={adapter=adapter,root=options.root,generation=options.generation,leases={},components=0,
        slotRecords=0,retained=0,encoders={},encoderCount=0,steps=0,abandoned=false,poisoned=false,fieldOnly=options.fieldOnly==true}
    assert(adapter:claimRetention(self,options.generation),'adapter retention owner already claimed')
    self.unknownRetention=0;self.poolCleanupDebt=0
    local function poison(lease,reason)
        if not self.fieldOnly then self.poisoned=true end;lease.poisoned=true
        -- A pure Lua ticket: the host scheduler services owned MID revocation
        -- before new work. Do not synchronously repaint an entire actor pool.
        if not self.abandoned then self.revocation=self.revocation or{generation=self.generation,reason=reason,epoch=adapter.epoch}end
    end
    function self:takeRevocation()local value=self.revocation;self.revocation=nil;return value end
    function self:stopAssignments()
        -- Pure Lua cancellation. Existing slot/stencil intents and exact
        -- acquisition tickets remain intact for the ordinary restore phases.
        self.poisoned=true
        return not self.abandoned
    end
    function self:stopFields(lease)
        if self.leases[lease.token]~=lease then return false end
        lease.poisoned=true;return true
    end
    function self:registerEncoder(material)
        if self.abandoned or self.poisoned or not adapter:materialCurrent(material)then return false end
        if self.encoders[material]then return true end
        if self.encoderCount>=M.MAX_ENCODERS or not adapter:registerSensor(material,self.generation)then return false end
        self.encoderCount=self.encoderCount+1;self.encoders[material]=true;return true
    end
    function self:acquire(record,restoring)
        restoring=restoring==true
        if self.abandoned or restoring and not self.fieldOnly or self.poisoned and not restoring then return nil,'inactive'end
        local token,why=adapter:bind(record,restoring);if not token then return nil,why end
        if not self.fieldOnly and token.root~=self.root then return nil,'root generation'end
        local existing=self.leases[token];if existing then if restoring then existing.poisoned=true end;return existing end
        if self.components>=M.MAX_COMPONENTS or not adapter:claim(token,self)then return nil,'component cap or claim'end
        local lease={token=token,slots={},queue={},activeCount=0,retained=0,captureIndex=1,draft={},fields=nil,steps=0,poisoned=restoring or nil}
        self.components=self.components+1;self.leases[token]=lease;return lease
    end
    local function enqueue(lease,slot,kind,material)
        if slot.pending then return false,'already queued'end
        local job={slot=slot,kind=kind,material=material,stage=kind=='assign'and 'capability'or 'releaseRead',healthy=true,sourceChanges=0}
        slot.pending=job;lease.queue[#lease.queue+1]=job;return true
    end
    function self:requestAssign(lease,index,material)
        if self.abandoned or self.poisoned or self.leases[lease.token]~=lease or lease.token.retired or not self.encoders[material]or not slotIndex(index)then return false,'inactive/slot/encoder'end
        local slot=lease.slots[index]
        if not slot then
            if self.slotRecords>=M.MAX_SLOT_RECORDS then return false,'slot cap'end
            slot={index=index,pins={},pinned={},overrides={},restoreAttempts=0};lease.slots[index]=slot;self.slotRecords=self.slotRecords+1
        end
        return enqueue(lease,slot,'assign',material)
    end
    function self:requestRelease(lease,index)
        if self.abandoned or self.leases[lease.token]~=lease or lease.token.retired or not slotIndex(index)then return false,'inactive/slot'end
        local slot=lease.slots[index];if not slot then return false,'missing slot'end
        return enqueue(lease,slot,'release')
    end
    function self:requestFields(lease,stencil)
        if self.abandoned or self.poisoned or lease.poisoned or self.leases[lease.token]~=lease or lease.token.retired
            or type(stencil)~='number'or stencil%1~=0 or stencil<241 or stencil>244 or lease.pendingFields or #lease.queue>0 then return false,'inactive/field tag'end
        local job={fieldOnly=true,kind='assign',stencil=stencil,stage=self.fieldOnly and type(adapter.transactFields)=='function'and'compoundFields'or'capability',healthy=true}
        lease.pendingFields=job;lease.queue[#lease.queue+1]=job;return true
    end
    function self:requestFieldsRelease(lease)
        if self.abandoned or self.leases[lease.token]~=lease or lease.token.retired or lease.pendingFields or #lease.queue>0 then return false,'inactive/pending fields'end
        local job={fieldOnly=true,kind='release',stage=self.fieldOnly and type(adapter.transactFields)=='function'and'compoundFields'or'restoreFieldRead',restoreIndex=#fields,healthy=true,batchFallback=lease.forceSingleRelease==true}
        lease.pendingFields=job;lease.queue[#lease.queue+1]=job;return true
    end
    function self:requestFieldsRefresh(lease,stencil)
        if not self.fieldOnly or type(adapter.transactFields)~='function'or type(adapter.renderRefreshEnabled)~='function'
            or not adapter:renderRefreshEnabled()or not lease or not lease.fieldsActive then return false,'inactive refresh'end
        local ok,why=self:requestFields(lease,stencil)
        if ok then lease.pendingFields.kind='refresh'end
        return ok,why
    end
    local function finish(lease,job,ok,reason)
        if job.fieldOnly then
            lease.pendingFields=nil;lease.lastFieldsResult=ok;lease.lastFieldsReason=reason
            if ok then lease.fieldsActive=job.kind~='release'end
        else job.slot.pending=nil;job.slot.lastResult=ok;job.slot.lastReason=reason end
        table.remove(lease.queue,1);return ok,ok and 'done'or(reason or 'error')
    end
    local function fail(lease,job,reason)
        poison(lease,reason);return finish(lease,job,false,reason)
    end
    local function originalRestored(lease,job)
        local slot=job.slot
        slot.restoreAttempts=0
        if slot.active then slot.active=false;lease.activeCount=lease.activeCount-1 end
        job.pinIndex=1;job.failedPins={};job.stage='releasePin';return true,'progress'
    end
    local function compoundFinished(lease,job,ok,why,owned,emptyLedger,retryable)
        local restoring=job.kind=='release'
        lease.lastFieldsRetryable=restoring and retryable==true or nil
        if restoring and retryable==true then lease.forceSingleRelease=true elseif restoring and ok then lease.forceSingleRelease=nil end
        if not ok then
            if restoring and emptyLedger==true and owned==0 then
                lease.compoundOwned=0;lease.compoundIntent=false
                return finish(lease,job,true,'native field ledger empty; physical restoration not claimed')
            end
            return fail(lease,job,why or'field tuple')
        end
        lease.compoundOwned=owned;lease.compoundIntent=owned~=0
        return finish(lease,job,true)
    end
    function self:canBatchFields(lease)
        local job=lease and lease.pendingFields
        return self.fieldOnly and not self.abandoned and type(adapter.transactFieldsBatch)=='function'
            and self.leases[lease.token]==lease and not lease.token.retired and job~=nil
            and lease.queue[1]==job and job.stage=='compoundFields'and not job.batchFallback
            and(job.kind=='release'or not self.poisoned and not lease.poisoned)
    end
    function self:stepFieldsBatch(leases)
        if type(leases)~='table'or #leases<1 or #leases>8 then return nil,'batch leases'end
        local jobs,tokens,intents,seen={},{},{},{};local first=leases[1]and leases[1].pendingFields
        if not first then return nil,'batch pending'end
        local restoring=first.kind=='release';local stencil=restoring and 0 or first.stencil
        for index,lease in ipairs(leases)do
            local job=lease.pendingFields
            if not self:canBatchFields(lease)or seen[lease]or job.kind~=first.kind
                or not restoring and job.stencil~=stencil then return nil,'batch cohort'end
            jobs[index]=job;tokens[index]=lease.token;intents[index]=lease.compoundIntent;seen[lease]=true
        end
        -- Intent precedes the entered native call for every possible prefix.
        -- An uncertain or cancelled reply therefore retains cleanup authority.
        for _,lease in ipairs(leases)do lease.compoundIntent=true end
        local result,why,restoreRetryHint=adapter:transactFieldsBatch(tokens,stencil,restoring,first.kind=='refresh')
        if self.abandoned then return nil,'inactive'end
        if not result then
            for index,lease in ipairs(leases)do
                if lease.pendingFields==jobs[index]then
                    lease.lastFieldsRetryable=restoring and restoreRetryHint==true or nil
                    if lease.lastFieldsRetryable then lease.forceSingleRelease=true end
                    fail(lease,jobs[index],why or'batch tuple uncertain')
                end
            end
            return nil,why or'batch tuple uncertain'
        end
        for index,lease in ipairs(leases)do
            if lease.pendingFields~=jobs[index]then return nil,'batch pending changed'end
        end
        for index,lease in ipairs(leases)do
            local item=result.items[index]
            if index>result.consumed or item.fallback then
                -- A fully validated suffix/fallback explicitly made no intent.
                lease.compoundIntent=intents[index]
                if item and item.fallback then jobs[index].batchFallback=true end
            else
                self.steps=self.steps+1;lease.steps=lease.steps+1
                compoundFinished(lease,jobs[index],item.ok,item.reason,item.owned,restoring and item.owned==0,item.retryable)
            end
        end
        return result
    end
    function self:step(lease)
        if self.abandoned or self.leases[lease.token]~=lease or lease.token.retired then return false,'inactive'end
        local job=lease.queue[1];if not job then return false,'empty'end
        self.steps=self.steps+1;lease.steps=lease.steps+1
        if job.kind~='release'and(self.poisoned or lease.poisoned)then return finish(lease,job,false,'poisoned')end
        local slot=job.slot;local stage=job.stage
        if stage=='compoundFields'then
            -- Only the private NativePort production adapter supplies this
            -- boundary. The service owns all original/held field values and
            -- records each native intent before its existing guarded CAS.
            lease.compoundIntent=true
            local restoring=job.kind=='release'
            local ok,why,owned,emptyLedger,retryable=adapter:transactFields(lease.token,restoring and 0 or job.stencil,restoring,job.kind=='refresh')
            if self.abandoned then return false,'inactive'end
            return compoundFinished(lease,job,ok,why,owned,emptyLedger,retryable)
        elseif stage=='capability'then
            local ok,why=adapter:ready(lease.token)
            if not ok then return fail(lease,job,why or 'capability')end
            job.armIndex=1;job.stage=lease.fields and(job.fieldOnly and 'armRead'or 'source')or 'capture';return true,'progress'
        elseif stage=='capture'then
            local name=fields[lease.captureIndex]
            local ok,value=adapter:readField(lease.token,name,false)
            if not ok then return fail(lease,job,'capture')end
            lease.draft[name]={original=value,baseline=value,owned=false,restoreAttempts=0}
            lease.captureIndex=lease.captureIndex+1
            if lease.captureIndex>#fields then lease.fields=lease.draft;lease.draft={};job.stage=job.fieldOnly and 'armRead'or 'source'end
            return true,'progress'
        elseif stage=='source'or stage=='verifySource'then
            local ok,actual=adapter:getMaterial(lease.token,slot.index,false)
            if not ok then return fail(lease,job,'source read')end
            if adapter:isSensor(actual)then
                if not slot.original or not slot.overrides[actual]then return fail(lease,job,'sensor baseline')end
                job.expected=actual
                job.armIndex=1;job.stage=stage=='verifySource'and 'setMaterial'or 'armRead'
            elseif actual~=slot.original or not slot.pinned[actual]then
                job.sourceChanges=job.sourceChanges+1
                if job.sourceChanges>3 then return fail(lease,job,'appearance churn')end
                job.candidate=actual;job.stage='retain'
            else job.expected=actual;job.armIndex=1;job.stage=stage=='verifySource'and 'setMaterial'or 'armRead'end
            return true,'progress'
        elseif stage=='retain'then
            local material=job.candidate
            if not slot.pinned[material]then
                if self.retained>=M.MAX_RETAINED then return fail(lease,job,'retention cap')end
                local ticket,held,why,uncertain=adapter:retain(material)
                if self.abandoned then return false,'inactive'end
                if ticket then
                    local pin={ticket=ticket,material=material,held=held,attempts=0}
                    slot.pins[#slot.pins+1]=pin;slot.pinned[material]=pin
                    self.retained=self.retained+1;lease.retained=lease.retained+1
                end
                if uncertain then self.unknownRetention=self.unknownRetention+1 end
                if not ticket or not held then return fail(lease,job,why or 'retention')end
            end
            slot.original=material;job.armIndex=1;job.stage='armRead';return true,'progress'
        elseif stage=='armRead'then
            local name=fields[job.armIndex]
            if not name then
                if job.fieldOnly then return finish(lease,job,true)end
                job.stage='verifySource';return true,'progress'
            end
            local ok,value=adapter:readField(lease.token,name,false)
            if not ok then return fail(lease,job,'arm read')end
            local field=lease.fields[name]
            if field.held==nil or value~=field.held then field.baseline=value end
            local wanted=name=='bRenderCustomDepth'and true or(name=='CustomDepthStencilValue'and(job.stencil or 241)or adapter.writeMask)
            if value~=wanted then
                if not field.owned then field.restoreAttempts=0 end
                job.expectedField=value;field.intent=true;field.owned=true;field.held=wanted;job.field=name;job.stage='armWrite'
            else job.armIndex=job.armIndex+1 end
            return true,'progress'
        elseif stage=='armWrite'then
            local why,actual
            job.wrote,why,actual=adapter:replaceField(lease.token,job.field,job.expectedField,lease.fields[job.field].held,false)
            if why=='field changed'then
                local field=lease.fields[job.field];field.baseline=actual;field.owned=false
                job.fieldChanges=(job.fieldChanges or 0)+1
                if job.fieldChanges>3 then return fail(lease,job,'stencil churn')end
                job.stage='armRead';return true,'progress'
            end
            job.stage='armVerify';return true,'progress'
        elseif stage=='armVerify'then
            local ok,actual=adapter:readField(lease.token,job.field,false)
            if not ok or actual~=lease.fields[job.field].held or not job.wrote then return fail(lease,job,'arm write')end
            job.armIndex=job.armIndex+1;job.stage='armRead';return true,'progress'
        elseif stage=='setMaterial'then
            if not slot.active then slot.active=true;lease.activeCount=lease.activeCount+1 end
            slot.assigned=job.material;slot.overrides[job.material]=true;slot.materialIntent=true
            local why,actual
            job.wrote,why,actual=adapter:replaceMaterial(lease.token,slot.index,job.expected,job.material,false,slot.pinned[slot.original]and slot.pinned[slot.original].ticket,slot.original)
            if why=='source changed'then
                slot.active=false;lease.activeCount=lease.activeCount-1
                job.stage='source';return true,'progress'
            end
            job.stage='verifyMaterial';return true,'progress'
        elseif stage=='verifyMaterial'then
            local ok,actual=adapter:getMaterial(lease.token,slot.index,false)
            if not ok or actual~=slot.assigned or not job.wrote then return fail(lease,job,'material write')end
            return finish(lease,job,true)
        elseif stage=='releaseRead'then
            if not slot.original then return originalRestored(lease,job)end
            local ok,actual=adapter:getMaterial(lease.token,slot.index,true)
            if not ok then return fail(lease,job,'restore read')end
            if actual==slot.original then return originalRestored(lease,job)
            elseif slot.overrides[actual]then
                if slot.restoreAttempts>=2 then return fail(lease,job,'restore latched')end
                job.expected=actual;job.stage='restoreMaterial';return true,'progress'
            else
                poison(lease,'external material');job.healthy=false;return originalRestored(lease,job)
            end
        elseif stage=='restoreMaterial'then
            slot.restoreAttempts=slot.restoreAttempts+1
            local _,why=adapter:replaceMaterial(lease.token,slot.index,job.expected,slot.original,true,slot.pinned[slot.original]and slot.pinned[slot.original].ticket,slot.original)
            if why=='source changed'then job.stage='releaseRead';return true,'progress'end
            job.stage='verifyRestore';return true,'progress'
        elseif stage=='verifyRestore'then
            local ok,actual=adapter:getMaterial(lease.token,slot.index,true)
            if not ok or actual~=slot.original then return fail(lease,job,'restore write')end
            return originalRestored(lease,job)
        elseif stage=='releasePin'then
            local pin=slot.pins[job.pinIndex]
            if pin then
                local result={consumed=false,clean=false}
                if pin.attempts<2 then pin.attempts=pin.attempts+1;result=adapter:releaseTicket(pin.ticket)end
                if result.consumed then
                    if slot.pinned[pin.material]==pin then slot.pinned[pin.material]=nil end
                    self.retained=self.retained-1;lease.retained=lease.retained-1
                    if not result.clean then self.poolCleanupDebt=self.poolCleanupDebt+1;job.healthy=false;poison(lease,'pool cleanup debt')end
                else job.failedPins[#job.failedPins+1]=pin;job.healthy=false;poison(lease,'claim release debt')end
                job.pinIndex=job.pinIndex+1;return true,'progress'
            end
            slot.pins=job.failedPins
            if lease.activeCount==0 and lease.fields then job.restoreIndex=#fields;job.stage='restoreFieldRead'
            else return finish(lease,job,job.healthy,job.healthy and nil or 'pin/external debt')end
            return true,'progress'
        elseif stage=='restoreFieldRead'then
            if not lease.fields then return finish(lease,job,true)end
            local name=fields[job.restoreIndex]
            if not name then return finish(lease,job,job.healthy,job.healthy and nil or 'restore debt')end
            local field=lease.fields[name]
            if not field.owned then job.restoreIndex=job.restoreIndex-1;return true,'progress'end
            if field.restoreAttempts>=2 then job.healthy=false;job.restoreIndex=job.restoreIndex-1;return true,'progress'end
            local ok,value=adapter:readField(lease.token,name,true)
            if not ok then return fail(lease,job,'field restore read')end
            if value~=field.held then field.baseline=value;field.owned=false;job.restoreIndex=job.restoreIndex-1
            else job.field=name;job.expectedField=value;job.stage='restoreFieldWrite'end
            return true,'progress'
        elseif stage=='restoreFieldWrite'then
            local field=lease.fields[job.field];field.restoreAttempts=field.restoreAttempts+1
            local _,why,actual=adapter:replaceField(lease.token,job.field,job.expectedField,field.baseline,true)
            if why=='field changed'then
                field.baseline=actual;field.owned=false;job.restoreIndex=job.restoreIndex-1;job.stage='restoreFieldRead';return true,'progress'
            end
            job.stage='restoreFieldVerify';return true,'progress'
        elseif stage=='restoreFieldVerify'then
            local ok,value=adapter:readField(lease.token,job.field,true)
            if not ok then return fail(lease,job,'field restore verify')end
            local field=lease.fields[job.field]
            if value==field.baseline then field.owned=false;field.restoreAttempts=0 else job.healthy=false;poison(lease,'field debt')end
            job.restoreIndex=job.restoreIndex-1;job.stage='restoreFieldRead';return true,'progress'
        end
        return fail(lease,job,'unknown stage')
    end
    function self:settleExtinct(lease)
        if not self.fieldOnly or self.abandoned or type(adapter.settleExtinct)~='function'
            or not lease or self.leases[lease.token]~=lease or lease.token.retired or not lease.poisoned
            or not lease.compoundIntent or lease.lastFieldsRetryable~=true or lease.pendingFields or #lease.queue>0 then return nil,'inactive extinction lease'end
        local settled,why=adapter:settleExtinct(lease.token)
        if settled~=true then return settled,why end
        -- Adapter accepted only its exact native old-ticket retirement ACK.
        -- No physical restoration or current replacement identity is claimed.
        lease.compoundOwned=0;lease.compoundIntent=false;lease.fieldsActive=false
        lease.lastFieldsResult=true;lease.lastFieldsReason=why;lease.lastFieldsRetryable=nil;lease.forceSingleRelease=nil
        return true,why
    end
    function self:retire(lease)
        if self.abandoned or self.leases[lease.token]~=lease or #lease.queue>0 or lease.activeCount~=0 or lease.fieldsActive or lease.compoundIntent
            or self.unknownRetention~=0 then return false end
        for _,field in pairs(lease.fields or{})do if field.owned then return false end end
        if lease.retained~=0 then return false end
        -- Pure Lua release of authority, never a second component scan.
        if not adapter:releaseClaim(lease.token,self,true)then return false end
        if self.fieldOnly then self.leases[lease.token]=nil;self.components=self.components-1 end
        return true
    end
    function self:abandon()
        if self.abandoned then return true end
        self.abandoned=true;self.poisoned=true
        self.abandonedClaims=self.retained;self.retained=0
        self.leases={};self.encoders={};self.revocation=nil
        -- Exclusive generation owner handoff is PURE LUA. It queues exact
        -- claims in the pool; no stale material/component/holder access here.
        return adapter:abandonRetention(self)
    end
    return self
end
return M
