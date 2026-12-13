-- Inert until explicitly constructed AND a protected native writer is ready.
-- One reusable scheduler; offer() receives the EXISTING discovery job's exact
-- ownership record. This module never enumerates actors or runs another scan.
local here=assert(debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])'))
local Pool=dofile(here..'thermal_material_pool.lua')
local Retention=dofile(here..'thermal_component_retention.lua')
local Adapter=dofile(here..'thermal_component_adapter.lua')
local Leases=dofile(here..'thermal_component_lease.lua')
local Native=dofile(here..'thermal_native_port.lua')
local M={MAX_RECORDS=2048,MAX_GROUPS=32,MAX_TIER_MIDS=128,MAX_COMPONENTS=512,MAX_GENERATIONS=128,MAX_STEPS=16,MAX_PHASE_RESUMES=1024,MAX_PURE_PHASES=8,
    MAX_CAPTURE_ATTEMPTS=3,CAPTURE_RETRY_SECONDS=1,MAX_STOP_RELEASE_ATTEMPTS=3,MAX_STOP_DEBT_RECHECKS=8,
    MAX_ACTIVE_RELEASE_RETRIES=3,ACTIVE_RELEASE_RETRY_SECONDS=1,FIELD_ADMISSIONS_PER_AUDIT=4,ACTIVE_SECOND_RPC_SECONDS=.004,
    RENDER_REFRESH_SECONDS=1,RENDER_SETTLE_SECONDS=.1,RENDER_BATCH_SECONDS=.1,RENDER_NEAR_DISTANCE_SQ=3000^2}
M.AREA_CAMERA_SECONDS=.25;M.AREA_FRESH_ADMISSIONS_PER_CLEANUP=4;M.AREA_PHASES_PER_CLEANUP=16
M.ARCHIVE_RECLAIM_SECONDS=.25;M.MAX_ARCHIVE_RECLAIM_STEPS=8
M.DISCOVERY_RECOVERY_SECONDS=.25
M.EVENT_CAMERA_SECONDS=.5
M.ACTIVE_NEAR_RETRY_SECONDS=.5;M.ACTIVE_NEAR_RETRY_DISTANCE_SQ=1000^2;M.MAX_ACTIVE_NEAR_COHORT=3
local supported={[3]=true,[4]=true,[5]=true,[6]=true,[7]=true,[8]=true,[9]=true,[11]=true,[13]=true,[14]=true,[15]=true}
local tiers={skin=true,clothing=true,gear=true,metal=true}
local tierNames={'skin','clothing','gear','metal'}
local tierIndices={skin=1,clothing=2,gear=3,metal=4}
local fieldStencils={skin=241,clothing=242,gear=243,metal=244}
local stoppingPhases={cameraStop=true,restore=true,restoreRetry=true,retire=true,neutralize=true,cameraRemove=true,release=true,drain=true,archiveReclaim=true}
local fieldQueuePhases={begin=true,create=true,configurePP=true,armed=true,cameraStage=true,cameraActivate=true,active=true}
local function sameIdentity(a,b)
    return a and b and a.address==b.address and a.class==b.class and a.serial==b.serial and a.name==b.name and a.object==b.object
end
local function discoveryKey(record)
    local p=record.ownership
    local function copy(id)return id and{address=id.address,class=id.class,serial=id.serial,name=id.name,object=id.object}end
    return {mesh=record.mesh,root=p.root,identity=copy(p.identity),owner=copy(p.owner)}
end
local function sameDiscovery(key,record)
    local p=record and record.ownership
    return p and key.mesh==record.mesh and key.root==p.root and sameIdentity(key.identity,p.identity)and sameIdentity(key.owner,p.owner)
end
local function finite(v)return type(v)=='number'and v==v and math.abs(v)<math.huge end
local function candidateBefore(a,b)
    -- Cached distance orders whole nearby outfits before farther core hints.
    -- Core/tier preference only breaks a distance tie; no native query or
    -- authority is acquired here. Oldest order keeps equal candidates stable.
    if a.background~=b.background then return not a.background end
    local ad,bd=a.distance or math.huge,b.distance or math.huge
    if ad~=bd then return ad<bd end
    if a.priority~=b.priority then return a.priority end
    local ar=(a.tier=='skin'or a.tier=='clothing')and 0 or 1
    local br=(b.tier=='skin'or b.tier=='clothing')and 0 or 1
    if ar~=br then return ar<br end
    return a.queuedOrder<b.queuedOrder
end
function M.new(dispatch,options)
    options=options or{}
    -- Loaded regional preparation borrows only the existing shared admission
    -- band. Global96/512 limits retain16roots/128parts for new foreground work.
    local backgroundRootLimit=options.eventDrivenFields==true and 80 or 4
    local backgroundPartLimit=options.eventDrivenFields==true and 384 or 64
    local port=Native.new(dispatch,{cooperative=options.cooperative==true,restoreRetryHint=options.restoreRetryHint});local pool=Pool.new(port.pool)
    local self={};local g,serial,busy,lastNow,lastCleanup,pending=nil,0,false,nil,nil,nil
    local requestDebtRetry,debtRetryEligible,extinctionEligible,requestExtinction,hintRestoring
    local quarantinedFieldDebt=0
    local clock=options.clock or os.clock
    local function stop(reason)
        if not g or g.stopping or g.stage=='abandoned'then return false end
        if not g.beginAttempted then
            -- start() only queued Lua work. No native generation exists, so
            -- generationEnd would invent an acquisition/cleanup transaction.
            lastCleanup={empty=true,neutralized=true,rowRemoved=true};g=nil;port:detach();return true
        end
        g.control=g.control+1;g.stopping=true;g.reason=reason or 'stop'
        -- Field tags do not replace any surface material. Remove this exact
        -- owned compositor first; component restoration still owns the view
        -- and must finish before the generation can close or be reused.
        g.stage=options.fieldOnly and g.cameraAttempted and'cameraStop'or'restore';g.cursor=1
        g.restoreRetries={};g.restoreRetryNext={};g.restoreRetryCursor=1
        g.auditQueue={};g.auditCount=0;g.auditActive=nil;g.auditDue=false
        g.renderRefreshQueue={};g.renderRefreshActive=nil
        g.collisionRetryQueue={}
        port.ordinaryAllowed=false;port.cancelled=true
        for _,group in ipairs(g.groups)do group.manager:stopAssignments()end
        return true
    end
    function self:stop(reason)return stop(reason)end
    function self:setAreaPreparing(value)
        -- Scheduling advice only; no readiness, capture or setter authority.
        if type(value)~='boolean'or not options.fieldOnly or not g or g.stopping then return false end
        if value and not g.areaPreparing then g.areaProgressAt=lastNow end
        g.areaPreparing=value
        if not value and g.lastCameraAudit then g.nextAudit=math.min(g.nextAudit,g.lastCameraAudit+(options.eventDrivenFields==true and M.EVENT_CAMERA_SECONDS or .1))end
        return true
    end
    function self:activate()
        -- Explicit integration barrier: root must finish retiring the previous
        -- vision backend before allowing any new camera row/effect. This is
        -- ordering only; it grants no native authority or readiness itself.
        if not g or g.stage~='armed'or g.stopping or pending then return false end
        g.stage='cameraStage';return true
    end
    function self:selectMode(mode)
        if not supported[mode]or not g or g.stage~='active'or g.stopping then return false end
        -- Applied on the existing EngineTick pump using the same owned row.
        g.selectedMode=mode
        return true
    end
    function self:start(scope,mode)
        if g or serial>=M.MAX_GENERATIONS or not supported[mode]or not port.available
            or not port:setScope(scope)then return false,'busy/unsupported/native unavailable'end
        local st=pool:stats();if st.faulted or st.quarantined>0 then return false,'retention fault latched'end
        serial=serial+1
        lastCleanup=nil;port.cancelled=false
        g={id='thermal-'..serial,epoch=scope.epoch,profile=scope.targetProfile,mode=mode,stage='begin',control=0,
            records={},byAddress={},groups={},byRoot={},groupSerial=0,groupCapSkips=0,rootStates={},rootStateCount=0,pp={},cursor=1,
            componentCleanup={},componentCleanupHead=1,closedLeases={},entriesByLease={},retiredTableRoots=setmetatable({},{__mode='k'}),componentRetirements=0,
            auditQueue={},auditHead=1,auditTail=1,auditCount=0,auditDue=false,nextAudit=0,components=0,bootstrapProgress=0,rootRetirements=0,
            renderRefreshQueue={},renderRefreshCount=0,admissionsSinceRefresh=0,nextRenderBatch=0,
            collisionRetryQueue={},collisionRestorePriorities=0,captureCalls=0,captureFailures=0,
            discoveryEvents={},discoveryEventCount=0,discoveryRecoveryUsed=setmetatable({},{__mode='k'}),
            discoveryRecoveryQueue={},discoveryRecoveryHead=1,discoveryRecoveryTail=1,discoveryRecoveryCount=0}
        return true,'queued' -- never an active/readiness claim
    end
    local function rootCanonical(state)
        for _=1,16 do if not state.parent then return state end;state=state.parent end
    end
    local function canonicalEntriesClosed(canonical)
        local tableSource=false
        for _,entry in ipairs(g.records)do
            if rootCanonical(entry.sourceState)==canonical
                or entry.nativeState and rootCanonical(entry.nativeState)==canonical then
                tableSource=tableSource or type(entry.sourceRoot)=='table'
                if not entry.closed or entry.captured and(not entry.lease or not g.closedLeases[entry.lease])then return false,tableSource end
            end
        end
        for _,group in ipairs(g.groups)do
            local state=g.rootStates[group.sourceRoot]or type(group.sourceRoot)=='table'and g.retiredTableRoots[group.sourceRoot]
            if state and rootCanonical(state)==canonical and(group.cleanup or group.state=='debt')then return false,tableSource end
        end
        return true,tableSource
    end
    local function hasTableSource(canonical)
        for _,entry in ipairs(g.records)do
            if type(entry.sourceRoot)=='table'and rootCanonical(entry.sourceState)==canonical then return true end
        end
        return false
    end
    local function independentCapturedLeaf(canonical,record)
        local proof=record and record.ownership;local id=proof and proof.identity
        if not proof or not id or not proof.nativeToken then return false end
        local prior=false
        for _,entry in ipairs(g.records)do
            if rootCanonical(entry.sourceState)==canonical
                or entry.nativeState and rootCanonical(entry.nativeState)==canonical then
                prior=prior or type(entry.sourceRoot)=='table'
                if entry.captured and not(entry.closed and entry.lease and g.closedLeases[entry.lease])then
                    local old=entry.record.ownership
                    -- A positive capture of a DIFFERENT leaf does not renew an
                    -- old leaf's authority. Same-address/ticket reuse still
                    -- waits for that exact old lease's private closing ACK.
                    if old.nativeToken==proof.nativeToken or old.identity.address==id.address then return false end
                end
            end
        end
        return prior
    end
    local function rootState(root,alias,captured)
        local state=g.rootStates[root]
        if not state and type(root)=='table'and g.retiredTableRoots[root]then return rootCanonical(g.retiredTableRoots[root])end
        if not state then
            if g.rootStateCount>=M.MAX_RECORDS*2 then return nil end
            state={retired=false,rank=0};g.rootStates[root]=state;g.rootStateCount=g.rootStateCount+1
        end
        state=rootCanonical(state);if not state then return nil end
        if not alias and type(root)~='table'then state.scalarSource=true end
        if alias then
            alias=rootCanonical(alias);if not alias then return nil end
            if options.fieldOnly and type(root)=='string'and state.retired and not alias.retired
                and not state.scalarSource and state~=alias and hasTableSource(alias)then
                local closed,tableSource=canonicalEntriesClosed(state)
                if closed and tableSource or independentCapturedLeaf(state,captured)then
                    -- Only a successful fresh capture reaches this alias edge.
                    -- Native root handles group independent leaf tickets; they
                    -- are not a revocation fence for a new table discovery.
                    -- Preserve old source/lease fences and every held debt.
                    g.rootStates[root]=alias;return alias
                end
            end
            if state~=alias then
                -- Bounded union by rank: <=4096 aliases imply depth<=12.
                -- Retiring either exact discovery/native alias revokes both.
                if state.rank<alias.rank then state,alias=alias,state end
                alias.parent=state;state.retired=state.retired or alias.retired
                state.scalarSource=state.scalarSource or alias.scalarSource
                if state.rank==alias.rank then state.rank=state.rank+1 end
            end
        end
        g.rootStates[root]=state;return state
    end
    function self:sourceRootClosed(root)
        if not options.fieldOnly or not g or busy or pending or g.stopping or g.stage~='active'then return false end
        local state=g.rootStates[root]or type(root)=='table'and g.retiredTableRoots[root]
        local canonical=state and rootCanonical(state);if not canonical then return false end
        local closed=canonicalEntriesClosed(canonical)
        return closed -- Scheduling observation only; no root is unretired here.
    end
    local function occupancy()
        local value={liveRecords=0,liveRoots=0,backgroundRecords=0,backgroundRoots=0,foregroundPendingRecords=0,foregroundSettling=0}
        local roots,backgroundRoots={},{}
        for _,entry in ipairs(g and g.records or{})do if not entry.closed then
            value.liveRecords=value.liveRecords+1
            local root=rootCanonical(entry.sourceState)or entry.sourceRoot
            if not roots[root]then roots[root]=true;value.liveRoots=value.liveRoots+1 end
            if entry.background then
                value.backgroundRecords=value.backgroundRecords+1
                if not backgroundRoots[root]then backgroundRoots[root]=true;value.backgroundRoots=value.backgroundRoots+1 end
            else
                if not entry.retiring and not entry.auditQueued and(entry.batchAssign
                    or entry.position>=g.cursor and(entry.state=='queued'or entry.state=='assigning'))then
                    value.foregroundPendingRecords=value.foregroundPendingRecords+1
                end
                if entry.renderRefreshQueued and entry.renderRefreshSettling then value.foregroundSettling=value.foregroundSettling+1 end
            end
        end end
        return value,roots,backgroundRoots
    end
    local function closeLease(lease)
        g.closedLeases[lease]=true
        local entry=g.entriesByLease[lease]
        if entry then
            entry.closed=true;entry.state='retired';entry.auditQueued=nil
            local group=entry.group
            if group and group.fieldOnly and(group.state=='active'or group.state=='debt')then
                local empty=true;for _,part in ipairs(group.records)do if not part.closed then empty=false;break end end
                if empty then group.state='retired' end -- no remaining child lease; source root itself stays admissible
            end
        end
    end
    local function compactClosedRecords()
        if not options.fieldOnly or pending or busy or g.stopping or g.stage~='active'or g.auditActive then return end
        for _,group in ipairs(g.groups)do if group.cleanup then return end end
        local kept,removed,activeStates={},{},{};local cursor
        for index,entry in ipairs(g.records)do
            local closed=entry.closed and(not entry.captured or entry.lease and g.closedLeases[entry.lease])
            if closed then removed[entry]=true;entry.auditQueued=nil
            else
                if not cursor and index>=g.cursor then cursor=#kept+1 end
                kept[#kept+1]=entry;entry.position=#kept
                local state=rootCanonical(entry.sourceState);if state then activeStates[state]=true end
                state=entry.nativeState and rootCanonical(entry.nativeState);if state then activeStates[state]=true end
            end
        end
        if #kept==#g.records then return end
        local retiredStates,closedGroups={},{}
        for _,group in ipairs(g.groups)do closedGroups[group]=true end
        for entry in pairs(removed)do if entry.group then closedGroups[entry.group]=true end end
        for group in pairs(closedGroups)do
            local records,leases={},{}
            for _,entry in ipairs(group.records)do
                if not removed[entry]then records[#records+1]=entry
                elseif entry.lease then group.seen[entry.lease]=nil;g.closedLeases[entry.lease]=nil;g.entriesByLease[entry.lease]=nil end
            end
            for _,lease in ipairs(group.leases)do if group.seen[lease]then leases[#leases+1]=lease end end
            group.records,group.leases=records,leases
            if group.state=='retired'and #records==0 and type(group.sourceRoot)=='table'then
                local state=g.rootStates[group.sourceRoot]or g.retiredTableRoots[group.sourceRoot]
                state=state and rootCanonical(state)
                if state and not state.scalarSource and group.root~=group.sourceRoot and g.rootStates[group.root]
                    and rootCanonical(g.rootStates[group.root])==state then
                    g.rootStates[group.root]=nil;g.rootStateCount=g.rootStateCount-1
                end
                if state and not activeStates[state]then retiredStates[state]=true end
            end
        end
        -- Closed table-root identity and retirement state remain cached while
        -- any caller retains that exact root. Scalar roots keep their bounded
        -- permanent fence. No live/debt root is removed from the strong map.
        for root,state in pairs(g.rootStates)do
            local canonical=rootCanonical(state)
            if retiredStates[canonical]and(type(root)=='table'or not canonical.scalarSource)then
                if type(root)=='table'then g.retiredTableRoots[root]=canonical end
                g.rootStates[root]=nil;g.rootStateCount=g.rootStateCount-1
            end
        end
        g.records=kept;g.cursor=cursor or #kept+1;g.byAddress={};g.components=0
        for _,entry in ipairs(kept)do
            local address=entry.discovery.identity.address;local row=g.byAddress[address]
            if not row then row={};g.byAddress[address]=row end
            row[entry.index]=entry
            if entry.lease and not entry.lease.token.retired then g.components=g.components+1 end
        end
    end
    local function captureRetryCurrent(entry)
        local state=entry and rootCanonical(entry.sourceState)
        return options.fieldOnly and entry and entry.captureRetryAt~=nil and finite(lastNow)
            and lastNow>=entry.captureRetryAt and (entry.captureAttempts or 0)<M.MAX_CAPTURE_ATTEMPTS
            and not entry.captured and not entry.group and not entry.lease and not entry.nativeState
            and not entry.retiring and not entry.closed and state and not state.retired
            and sameDiscovery(entry.discovery,entry.record)
    end
    local function enqueueAudit(entry)
        entry.state='queued';entry.auditQueued=true;g.auditQueue[g.auditTail]=entry
        g.auditTail=g.auditTail%M.MAX_RECORDS+1;g.auditCount=g.auditCount+1
    end
    local function areaPeriodicAllowed(now)
        return not g.areaPreparing or finite(now)and finite(g.areaProgressAt)and now-g.areaProgressAt>=1
            and now>=(g.areaPeriodicAt or 0)
    end
    local function armed(entry)
        -- A successful typed arm already dirties render state. Shipping event
        -- mode never schedules a second blind repaint, even after an audit.
        if options.eventDrivenFields==true then return end
        if not options.fieldOnly or not g.ready or g.ready.componentRenderRefresh~=true
            or entry.renderRefreshQueued or entry.retiring or entry.closed then return end
        local settling=not entry.renderSettled
        if not settling and not areaPeriodicAllowed(lastNow)then return end
        if not settling and(not finite(entry.distance)or entry.distance>M.RENDER_NEAR_DISTANCE_SQ
            or lastNow<(entry.nextRenderRefresh or 0))then return end
        -- One finite settling job after initial arm. Periodic jobs arise only
        -- from an existing near component's completed ordinary field audit.
        -- Scalar distances are advisory; native renews every writer proof.
        if #g.renderRefreshQueue>=M.MAX_COMPONENTS then return end
        entry.renderRefreshQueued=true
        entry.renderRefreshSettling=settling
        entry.renderRefreshDue=settling and lastNow+M.RENDER_SETTLE_SECONDS or lastNow
        g.renderRefreshQueue[#g.renderRefreshQueue+1]=entry
    end
    local function countBatch(result,action)
        -- Already normalized plain results only. No getters, dispatch, lease
        -- decisions or new authority are involved in these bounded counters.
        if not g then return end
        local function add(key,value)g[key]=math.min((g[key]or 0)+(value or 1),1000000)end
        add('fieldBatchCalls')
        if type(result)~='table'or getmetatable(result)~=nil then add('fieldBatchNoOutcome');return end
        local consumed=rawget(result,'consumed');local items=rawget(result,'items')
        if type(consumed)~='number'or consumed%1~=0 or consumed<0 or consumed>3
            or type(items)~='table'or getmetatable(items)~=nil then add('fieldBatchNoOutcome');return end
        add('fieldBatchItems',consumed)
        if rawget(result,'deferred')==true then add('fieldBatchDeferred')end
        for index=1,consumed do
            local item=rawget(items,index)
            if type(item)=='table'and getmetatable(item)==nil then
                if rawget(item,'fallback')==true then add('fieldBatchFallbacks')
                elseif rawget(item,'ok')==false then add('fieldBatchFailures')end
                if rawget(item,'ok')==false then
                    local why=rawget(item,'reason')
                    if type(why)=='string'then
                        local provider=rawget(item,'providerStatus')
                        g.lastBatchFailure=action..':'..why:sub(1,96):gsub('[^A-Za-z0-9 _:%-;=%.]','_')
                            ..(type(provider)=='number'and';provider='..provider or'')
                    end
                end
            end
        end
    end
    function self:offer(record,index,tier,distance)
        if options.fieldOnly then index=0 end -- one field tuple for the entire component
        if g and #g.records>=(options.fieldOnly and M.MAX_COMPONENTS or M.MAX_RECORDS)then compactClosedRecords()end
        -- During bootstrap this only queues bounded Lua discovery records.
        -- Native capture, leases and field writes remain in active phase only.
        local queuing=g and(g.stage=='active'or options.fieldOnly and fieldQueuePhases[g.stage])
        if not g or g.stopping or not queuing or not tiers[tier]or type(record)~='table'
            or type(record.ownership)~='table'or type(index)~='number'or index%1~=0 or index<0 or index>=128 then return false,'inactive/record/slot'end
        local proof=record.ownership;local id=proof.identity
        if type(id)~='table'or type(id.address)~='number'or proof.root==nil then return false,'identity/cap'end
        local at=g.byAddress[id.address]
        if at and at[index]then
            -- A discovery address is not a new native weak identity. Preserve
            -- the old lease and let only its exact retryable restoring endpoint
            -- close before any fresh capture/admission can reuse this address.
            if options.fieldOnly and requestDebtRetry then
                requestDebtRetry(at[index],true)
                if hintRestoring then hintRestoring(at[index],distance)end
            end
            return false,'already queued'
        end
        if #g.records>=(options.fieldOnly and M.MAX_COMPONENTS or M.MAX_RECORDS)then return false,'component/record cap'end
        if options.fieldOnly and record.nativeBackground==true then
            local used,roots,backgroundRoots=occupancy()
            local state=g.rootStates[proof.root];local key=state and rootCanonical(state)or proof.root
            if g.stage~='active'or not g.ready or g.ready.ready~=true or g.ready.writerPermission~='Verified'
                or g.areaPreparing or used.foregroundPendingRecords>0 or used.foregroundSettling>0
                or used.liveRecords>=384 or used.backgroundRecords>=backgroundPartLimit
                or not roots[key]and used.liveRoots>=80 or not backgroundRoots[key]and used.backgroundRoots>=backgroundRootLimit then
                return false,'background reserve/foreground readiness'
            end
        end
        local sourceState=rootState(proof.root)
        if not sourceState or sourceState.retired then return false,'retired root/cap'end
        at=at or{};g.byAddress[id.address]=at
        if(g.offerSerial or 0)>=9007199254740991 then return false,'queue order exhausted'end
        g.offerSerial=(g.offerSerial or 0)+1
        local entry={record=record,sourceRoot=proof.root,index=index,tier=tier,state='queued',position=#g.records+1,queuedOrder=g.offerSerial,
            distance=finite(distance)and distance>=0 and distance or nil,priority=options.fieldOnly and record.nativePriority==true,
            background=options.fieldOnly and record.nativeBackground==true or false,
            sourceState=sourceState,discovery=options.fieldOnly and discoveryKey(record)or nil,
            captured=g.stage=='active'and proof.nativeToken~=nil and proof.rootToken~=nil}
        at[index]=entry;g.records[#g.records+1]=entry
        return true
    end
    function self:audit(record,index)
        if options.fieldOnly then index=0 end
        local id=type(record)=='table'and type(record.ownership)=='table'and record.ownership.identity
        local row=g and type(id)=='table'and g.byAddress[id.address]
        local entry=row and row[index]
        if pending then return false,'phase pending'end
        if not g or g.stopping or g.stage~='active'then return false,'inactive'end
        if not entry then return false,'component not queued'end
        if entry.auditQueued or entry.renderRefreshQueued then return false,'already queued'end
        if entry.retiring or entry.closed then return false,'component retiring'end
        if entry.state~='active'then return false,'component not active'end
        if g.auditCount+(g.auditActive and 1 or 0)>=M.MAX_RECORDS then return false,'audit cap'end
        if not entry.group or entry.group.state~='active'then return false,'root inactive'end
        if options.fieldOnly and not sameDiscovery(entry.discovery,record)then return false,'discovery changed'end
        enqueueAudit(entry)
        return true,'queued' -- exact existing slot only, no all-component/actor walk
    end
    function self:offerComponent(record,tier,distance)
        if not options.fieldOnly then return false,'field route required'end
        return self:offer(record,0,tier,distance)
    end
    function self:updateComponentDistance(record,distance,priority)
        -- Current scanner metadata can reorder an unstarted local job without
        -- borrowing any native authority or entering another discovery lane.
        local id=record and record.ownership and record.ownership.identity
        local row=g and id and g.byAddress[id.address];local entry=row and row[0]
        if not options.fieldOnly or not g or g.stopping or not fieldQueuePhases[g.stage]
            or not entry or entry.closed
            or not finite(distance)or distance<0 or type(priority)~='boolean'
            or not sameDiscovery(entry.discovery,record)then return false end
        if entry.retiring or entry.componentDebt or entry.group and entry.group.state=='debt'then
            -- Existing scanner metadata may order an already permitted exact
            -- restoring retry. It neither renews ownership nor enqueues work;
            -- the bounded urgent cooldown, ordinary rotating lane and native
            -- retry cap still apply. No request is entered by this hint.
            if not(debtRetryEligible(entry)or extinctionEligible(entry))or not finite(lastNow)then return false end
            entry.restoreDistanceHint=distance;entry.restoreHintAt=lastNow
            if options.eventDrivenFields==true and distance<=M.ACTIVE_NEAR_RETRY_DISTANCE_SQ then g.nearDebtHintSeen=true end
            return true
        end
        if entry.started then return false end
        entry.distance=distance;entry.priority=priority;return true
    end
    function self:setComponentBackground(record,value)
        -- Pure scheduling provenance. Promotion never changes native tokens,
        -- captured originals, pending requests or entered field transactions.
        local id=record and record.ownership and record.ownership.identity
        local row=g and id and g.byAddress[id.address];local entry=row and row[0]
        if not options.fieldOnly or not g or g.stopping or type(value)~='boolean'
            or not entry or entry.closed or not sameDiscovery(entry.discovery,record)then return false end
        if value and not entry.background then
            local used,_,roots=occupancy();local key=rootCanonical(entry.sourceState)or entry.sourceRoot
            if used.liveRecords>384 or used.liveRoots>80 or used.backgroundRecords>=backgroundPartLimit
                or not roots[key]and used.backgroundRoots>=backgroundRootLimit then return false end
        end
        entry.background=value;return true
    end
    function self:setRootBackground(root,value)
        if not options.fieldOnly or not g or g.stopping or g.stage~='active'or type(value)~='boolean'then return false,'inactive'end
        if busy or pending then return false,'pending'end
        local state=g.rootStates[root]or type(root)=='table'and g.retiredTableRoots[root]
        state=state and rootCanonical(state)
        if not state then return false,'unknown root'end
        if state.retired then return false,'retired root'end
        local rows,newParts,key,healthy={},0,nil,true
        for _,entry in ipairs(g.records)do if not entry.closed and entry.sourceRoot==root then
            rows[#rows+1]=entry;key=rootCanonical(entry.sourceState)or root
            if not entry.background then newParts=newParts+1 end
            local lease=entry.lease
            if entry.retiring or entry.state~='active'or entry.auditQueued or entry.renderRefreshQueued
                or not entry.captured or not entry.group or entry.group.state~='active'
                or not lease or lease.pendingFields or lease.poisoned or not lease.compoundIntent
                or lease.lastFieldsResult~=true or g.closedLeases[lease]then healthy=false end
        end end
        if #rows==0 then return false,'unknown root'end
        if value then
            local used,_,roots=occupancy()
            if g.areaPreparing and not healthy then return false,'root not ready'end
            -- Demoting an already healthy owned root allocates no record or
            -- lease. Its existing foreground occupancy need not pass the new
            -- background-admission reserve, but total and BG caps still hold.
            if used.liveRecords>M.MAX_COMPONENTS or used.liveRoots>96
                or not healthy and(used.liveRecords>384 or used.liveRoots>80)
                or used.backgroundRecords+newParts>backgroundPartLimit
                or key and not roots[key]and used.backgroundRoots>=backgroundRootLimit then return false,'background reserve/foreground readiness'end
        end
        -- One pure Lua commit: an outfit cannot be partially demoted beyond
        -- the finite background reservation while the remainder escapes quota.
        for _,entry in ipairs(rows)do entry.background=value end
        return true
    end
    function self:fieldExpectation(record)
        -- Pure scheduling observation, never a setter/capture capability. The
        -- caller must observe its actual current leaf; native repeats all
        -- identity/owner/world/path/view/stack proofs on any requested repair.
        if options.eventDrivenFields~=true or not options.fieldOnly then return nil,nil,'legacy'end
        local id=record and record.ownership and record.ownership.identity
        local row=g and id and g.byAddress[id.address];local entry=row and row[0]
        if not g or g.stopping or g.stage~='active'or not entry or not sameDiscovery(entry.discovery,record)
            or entry.retiring or entry.closed then return nil,nil,'unavailable'end
        if entry.state=='queued'or entry.state=='assigning'or entry.auditQueued
            or entry.lease and entry.lease.pendingFields then return nil,nil,'pending'end
        if entry.state~='active'or not entry.group or entry.group.state~='active'or not entry.lease
            or entry.componentDebt or entry.lease.poisoned or entry.lease.lastFieldsResult~=true then return nil,nil,'unavailable'end
        local mask=entry.group.adapter.writeMask
        if not finite(mask)or mask%1~=0 or mask<0 or mask>255 then return nil,nil,'unavailable'end
        return fieldStencils[entry.tier],mask,'active'
    end
    function self:auditComponent(record,tier,distance,renderChanged)
        if not options.fieldOnly or not tiers[tier]then return false,'field route/tier'end
        local id=record and record.ownership and record.ownership.identity
        local row=g and id and g.byAddress[id.address];local entry=row and row[0]
        if not g or g.stopping or g.stage~='active'then return false,'inactive'end
        if not entry then if pending then return false,'phase pending'end;return self:offerComponent(record,tier,distance)end
        if not sameDiscovery(entry.discovery,record)then
            if requestDebtRetry then requestDebtRetry(entry,true);hintRestoring(entry,distance)end
            return false,'discovery changed'
        end
        if not pending and entry.closed and entry.lease and g.closedLeases[entry.lease]and entry.lease.token.retired then
            -- A verified streaming release may retire this local entry while
            -- Vision still holds the same positive discovery record. Only its
            -- exact clean slot is reusable; debt and retired root fences stay.
            row[0]=nil;return self:offerComponent(record,tier,distance)
        end
        if not entry.started and finite(distance)and distance>=0 then entry.distance=distance;entry.priority=record.nativePriority==true end
        if entry.state=='skipped'then
            if entry.auditQueued then return false,'already queued'end
            if entry.discoveryRecoveryOnly then return false,'discovery recovery already attempted'end
            if(entry.captureAttempts or 0)>=M.MAX_CAPTURE_ATTEMPTS then return false,'capture attempts exhausted'end
            if entry.captureRetryAt~=nil and finite(lastNow)and lastNow<entry.captureRetryAt then return false,'capture retry pending'end
            if not captureRetryCurrent(entry)then return false,'capture retry unavailable'end
            if g.auditCount+(g.auditActive and 1 or 0)>=M.MAX_RECORDS then return false,'audit cap'end
            -- Discovery reoffers the exact live component. Only a failed
            -- capture before group/lease admission can use this bounded path;
            -- the next native capture must establish all authority afresh.
            entry.captureRetryQueued=true;enqueueAudit(entry)
        else local queued,why=self:audit(record,0);if not queued then return false,why end end
        entry.tier=tier
        -- Only a positively observed renderer transition may request the new
        -- non-destructive native helper; never send a mixed-version off/on.
        if options.eventDrivenFields==true and renderChanged==true and g.ready.componentRenderRefreshNoToggle==true then
            entry.renderChangeRequested=true
        end
        return true,'queued'
    end
    local function cleanExhausted(record,queued)
        local id=record and record.ownership and record.ownership.identity
        local row=g and id and g.byAddress[id.address];local entry=row and row[0]
        if not options.fieldOnly or not g or g.stopping or g.stage~='active'or busy
            or not g.ready or g.ready.ready~=true or g.ready.writerPermission~='Verified'
            or not entry or not sameDiscovery(entry.discovery,record)or entry.state~='skipped'
            or(entry.captureAttempts or 0)<M.MAX_CAPTURE_ATTEMPTS or entry.discoveryRecoveryOnly
            or entry.captured or entry.group or entry.lease or entry.nativeState or entry.retiring or entry.closed
            or entry.auditQueued or entry.captureRetryQueued or entry.batchAssign or entry.renderRefreshQueued
            or not queued and entry.discoveryRecoveryQueued or g.discoveryRecoveryUsed[record]
            or not finite(lastNow)or not finite(entry.captureFailedAt)
            or lastNow-entry.captureFailedAt<M.DISCOVERY_RECOVERY_SECONDS then return end
        local root=rootCanonical(entry.sourceState)
        if not root or root.retired then return end
        return entry
    end
    function self:wantsDiscoveryRecovery(record)return cleanExhausted(record)~=nil end
    function self:beginDiscoveryRecovery(root)
        local state=g and g.rootStates[root];state=state and rootCanonical(state)
        if not options.fieldOnly or not g or g.stopping or g.stage~='active'or busy or not state or state.retired
            or g.discoveryEventCount>=M.MAX_STEPS then return end
        local event={};g.discoveryEvents[event]={root=root,generation=g,control=g.control,rows={},seen={}}
        g.discoveryEventCount=g.discoveryEventCount+1;return event
    end
    function self:observeDiscoveryRecovery(event,record,fresh)
        local proof=g and g.discoveryEvents[event];local entry=cleanExhausted(record)
        if not proof or proof.generation~=g or proof.control~=g.control or not entry or proof.root~=entry.sourceRoot
            or not sameDiscovery(entry.discovery,{mesh=record.mesh,ownership=fresh})or proof.seen[record]
            or #proof.rows>=M.MAX_COMPONENTS then return false end
        proof.seen[record]=true;proof.rows[#proof.rows+1]={record=record,entry=entry};return true
    end
    function self:cancelDiscoveryRecovery(event)
        if g and g.discoveryEvents[event]then g.discoveryEvents[event]=nil;g.discoveryEventCount=g.discoveryEventCount-1 end
    end
    function self:completeDiscoveryRecovery(event,root)
        local proof=g and g.discoveryEvents[event]
        self:cancelDiscoveryRecovery(event) -- exact one-use scan event, including rejected completion
        if not proof or proof.generation~=g or proof.control~=g.control or proof.root~=root or g.stopping then return false end
        for _,row in ipairs(proof.rows)do
            if g.discoveryRecoveryCount<M.MAX_COMPONENTS and cleanExhausted(row.record)==row.entry then
                row.entry.discoveryRecoveryQueued=true
                g.discoveryRecoveryQueue[g.discoveryRecoveryTail]=row
                g.discoveryRecoveryTail=g.discoveryRecoveryTail%M.MAX_COMPONENTS+1
                g.discoveryRecoveryCount=g.discoveryRecoveryCount+1
            end
        end
        return true
    end
    local function recoverDiscovery()
        if not g or pending or busy or g.stopping or g.stage~='active'or g.auditActive
            or g.discoveryRecoveryCount==0 or pool:stats().debt>0 then return end
        for _,group in ipairs(g.groups)do if group.cleanup then return end end
        if g.componentCleanup[g.componentCleanupHead]then return end
        local row=g.discoveryRecoveryQueue[g.discoveryRecoveryHead]
        g.discoveryRecoveryQueue[g.discoveryRecoveryHead]=nil
        g.discoveryRecoveryHead=g.discoveryRecoveryHead%M.MAX_COMPONENTS+1
        g.discoveryRecoveryCount=g.discoveryRecoveryCount-1
        local entry=cleanExhausted(row.record,true);row.entry.discoveryRecoveryQueued=nil
        if entry~=row.entry then return end
        if entry.background then
            local used=occupancy()
            if g.areaPreparing or used.foregroundPendingRecords>0 or used.foregroundSettling>0 then return end
        end
        -- No capture/token/lease/field intent ever existed for this entry.
        -- Replace only this clean failed queue cell; all owned journals remain.
        entry.closed=true;entry.state='retired';g.byAddress[entry.discovery.identity.address][0]=nil
        compactClosedRecords()
        local accepted=self:offerComponent(row.record,entry.tier,entry.distance)
        if accepted then
            local fresh=g.byAddress[entry.discovery.identity.address][0]
            fresh.discoveryRecoveryOnly=true;g.discoveryRecoveryUsed[row.record]=true
            g.discoveryRecoveryAdmissions=math.min((g.discoveryRecoveryAdmissions or 0)+1,1000000)
        else
            entry.closed=nil;entry.state='skipped';entry.position=#g.records+1;g.records[#g.records+1]=entry
            local at=g.byAddress[entry.discovery.identity.address]or{};g.byAddress[entry.discovery.identity.address]=at;at[0]=entry
        end
    end
    function self:abandon(reason)
        if not g then return true end
        -- ZERO native/UE callbacks, including authority getters. Only exact
        -- pool owners are handed to the frozen O(1) pure-Lua abandon queue.
        g.control=g.control+1;g.reason=reason or 'context lost';g.stage='abandoned';g.stopping=true
        pending=nil -- discard the pure Lua continuation; never resume an old authority context
        port:detach()
        for _,group in ipairs(g.groups)do group.manager:abandon();if group.owner then pool:abandon(group.owner)end end
        if g.owner then pool:abandon(g.owner);g.owner=nil end
        g.records={};g.byAddress={};g.byRoot={};g.rootStates={};g.groups={};g.pp={};g.auditQueue={};g.auditCount=0;g.auditActive=nil
        return true
    end
    local function groupFor(entry)
        local root=entry.record.ownership.root;local group=g.byRoot[root]
        local state=rootCanonical(entry.nativeState or entry.sourceState)
        if group and group.state~='retired'and(not options.fieldOnly
            or group.revocationState and rootCanonical(group.revocationState)==state)then return group end
        if options.fieldOnly then
            -- Held old discovery groups coexist with a freshly captured leaf
            -- cohort on the same native root handle. Reuse only this source's
            -- own group, including its restoring/debt group.
            for _,candidate in ipairs(g.groups)do
                if candidate.root==root and candidate.state~='retired'and candidate.revocationState
                    and rootCanonical(candidate.revocationState)==state then return candidate end
            end
        end
        local slot=#g.groups+1
        for index,candidate in ipairs(g.groups)do
            if candidate.state=='retired'and not candidate.owner and not candidate.cleanup then slot=index;break end
        end
        -- Field roots are metadata only, bounded by the existing native128-root
        -- table. They share one adapter/manager and allocate no tier MID owners.
        if slot>(options.fieldOnly and 128 or M.MAX_GROUPS)then g.groupCapSkips=math.min(g.groupCapSkips+1,M.MAX_RECORDS);return nil end
        if options.fieldOnly then
            if not g.fieldManager then
                local retention=Retention.new(pool,g.id..'-fields')
                local adapter=port:componentAdapter(g.id,{epoch=g.epoch,targetProfile=g.profile,
                    reflection=g.ready.reflection,system=g.ready.system,systemIdentity=g.ready.systemIdentity,retention=retention,fieldOnly=true,
                    componentSettleExtinct=g.ready.componentSettleExtinct==true,componentRenderRefresh=g.ready.componentRenderRefresh==true
                        and(options.eventDrivenFields~=true or g.ready.componentRenderRefreshNoToggle==true)})
                g.fieldManager=Leases.new(adapter,{root=g.id,generation=g.id..'-fields',fieldOnly=true});g.fieldAdapter=adapter
            end
            group={adapter=g.fieldAdapter,manager=g.fieldManager,fieldOnly=true,root=root,sourceRoot=entry.sourceRoot,revocationState=state,
                leases={},seen={},records={},materials={},state='active'}
            local previous=g.groups[slot]
            if previous and g.byRoot[previous.root]==previous then g.byRoot[previous.root]=nil end
            g.groups[slot]=group;g.byRoot[root]=group;return group
        end
        g.groupSerial=g.groupSerial+1;local cohort=g.id..'-root-'..g.groupSerial
        local retention=Retention.new(pool,cohort)
        local adapter=port:componentAdapter(g.id,{epoch=g.epoch,targetProfile=g.profile,
            reflection=g.ready.reflection,system=g.ready.system,systemIdentity=g.ready.systemIdentity,retention=retention})
        local owner=pool:newOwner(g.id..'-tiers-'..g.groupSerial)
        if not owner then adapter:abandon();return nil end
        group={adapter=adapter,manager=Leases.new(adapter,{root=root,generation=cohort}),
            root=root,sourceRoot=entry.sourceRoot,rootToken=entry.record.ownership.rootToken,owner=owner,materials={},encoders={},
            leases={},seen={},records={},state='active'}
        local previous=g.groups[slot]
        if previous and g.byRoot[previous.root]==previous then g.byRoot[previous.root]=nil end
        g.groups[slot]=group;g.byRoot[root]=group;return group
    end
    local function retireGroup(group,reason)
        if group.state~='active'then return false end
        local state=group.revocationState or g.rootStates[group.root]or g.rootStates[group.sourceRoot];state=state and rootCanonical(state)
        if state then state.retired=true end -- keep failed roots revoked after their cleaned slot is reused
        if g.auditActive and g.auditActive.group==group then g.auditActive.auditQueued=nil;g.auditActive=nil end
        g.rootRetirements=math.min(g.rootRetirements+1,options.fieldOnly and 128 or M.MAX_GROUPS)
        g.lastRootFailure=type(reason)=='string'and reason:sub(1,96):gsub('[^A-Za-z0-9 _:%-;=%.]','_')or 'root retired'
        group.state='retiring';group.reason=reason
        if group.fieldOnly then for _,lease in ipairs(group.leases)do group.manager:stopFields(lease)end
        else group.manager:stopAssignments()end
        group.cleanup={stage='restore',cursor=1};return true
    end
    local function retireComponent(entry,reason)
        if entry.closed or entry.retiring then return true end
        entry.retiring=true;entry.state='retiring';entry.auditQueued=nil
        if g.auditActive==entry then g.auditActive=nil end
        if entry.lease then entry.group.manager:stopFields(entry.lease)end
        -- One bounded record only. A departed part does not revoke its NPC's
        -- other exact leases or permanently retire the native root alias.
        g.componentCleanup[#g.componentCleanup+1]=entry
        g.componentRetirements=math.min(g.componentRetirements+1,M.MAX_COMPONENTS)
        g.lastRootFailure=type(reason)=='string'and reason:sub(1,96):gsub('[^A-Za-z0-9 _:%-;=%.]','_')or 'component retired'
        return true
    end
    debtRetryEligible=function(entry)
        local lease=entry and entry.lease
        if not options.fieldOnly or not g or g.stopping or g.stage~='active'or not entry or entry.closed
            or entry.debtRetryQueued or entry.collisionRetryRequested or not lease or not lease.compoundIntent
            or lease.lastFieldsRetryable~=true or lease.pendingFields
            or not(entry.componentDebt or entry.group and entry.group.state=='debt')
            or(entry.activeDebtRetries or 0)>=M.MAX_ACTIVE_RELEASE_RETRIES then return false end
        return true
    end
    extinctionEligible=function(entry)
        local lease=entry and entry.lease
        return options.fieldOnly==true and options.eventDrivenFields==true and g~=nil and not g.stopping and g.stage=='active'
            and g.ready and g.ready.componentSettleExtinct==true and entry~=nil and not entry.closed
            and not entry.debtRetryQueued and not entry.collisionRetryRequested
            and lease~=nil and lease.compoundIntent and lease.lastFieldsRetryable==true and not lease.pendingFields
            and(entry.componentDebt or entry.group and entry.group.state=='debt')
            and entry.group~=nil and not entry.group.cleanup
            and(entry.activeDebtRetries or 0)>=M.MAX_ACTIVE_RELEASE_RETRIES
            and finite(lastNow)and(not entry.lastExtinctionProbeAt or lastNow-entry.lastExtinctionProbeAt>=M.ACTIVE_RELEASE_RETRY_SECONDS)
    end
    hintRestoring=function(entry,distance)
        if not extinctionEligible(entry)or not finite(distance)or distance<0 then return false end
        entry.restoreDistanceHint=distance;entry.restoreHintAt=lastNow
        if distance<=M.ACTIVE_NEAR_RETRY_DISTANCE_SQ then g.nearDebtHintSeen=true end
        return true
    end
    requestExtinction=function(entry,priority)
        if not extinctionEligible(entry)then return false end
        -- Reuse the existing backed-off restoring queue/cadence. Exhausted
        -- write retries stay exhausted: this separate native capability can
        -- only acknowledge an OLD weak slot's positive extinction.
        entry.lastExtinctionProbeAt=lastNow;entry.extinctionOnly=true;entry.debtRetryQueued=true;entry.state='retiring'
        if priority then table.insert(g.componentCleanup,g.componentCleanupHead,entry)
        else g.componentCleanup[#g.componentCleanup+1]=entry end
        return true
    end
    requestDebtRetry=function(entry,priority,servicing)
        if not debtRetryEligible(entry)then return false end
        if pending and not servicing then
            -- Do not insert before a cleanup cursor held by an entered logical
            -- phase. This pure request is serviced at the next safe boundary.
            entry.collisionRetryRequested=true;g.collisionRetryQueue[#g.collisionRetryQueue+1]=entry
            return true
        end
        entry.activeDebtRetries=(entry.activeDebtRetries or 0)+1;entry.debtRetryQueued=true;entry.state='retiring'
        entry.lastActiveDebtRetryAt=lastNow;entry.restoreHintAt=nil
        if priority then
            table.insert(g.componentCleanup,g.componentCleanupHead,entry)
            g.collisionRestorePriorities=math.min(g.collisionRestorePriorities+1,1000000)
        else g.componentCleanup[#g.componentCleanup+1]=entry end
        return true
    end
    local function queueNearDebtRetries(now)
        if not options.fieldOnly or options.eventDrivenFields~=true or not g or g.stopping or g.stage~='active'
            or not g.nearDebtHintSeen or not finite(now)or now<(g.nextNearDebtRetry or 0)then return end
        g.nextNearDebtRetry=now+M.ACTIVE_NEAR_RETRY_SECONDS
        -- Advisory metadata orders only native-qualified held restoring jobs.
        -- This does not clear debt, renew a token or reopen ordinary admission.
        local function eligible(entry)
            return(debtRetryEligible(entry)or extinctionEligible(entry))and entry.group~=nil and entry.group.manager~=nil and entry.group.root~=nil
                and(entry.group.state=='active'or entry.group.state=='debt')
                and finite(entry.restoreDistanceHint)and entry.restoreDistanceHint<=M.ACTIVE_NEAR_RETRY_DISTANCE_SQ
                and finite(entry.restoreHintAt)and now>=entry.restoreHintAt and now-entry.restoreHintAt<=1
        end
        local function before(a,b)
            local at=math.max(a.lastActiveDebtRetryAt or -math.huge,a.lastExtinctionProbeAt or -math.huge)
            local bt=math.max(b.lastActiveDebtRetryAt or -math.huge,b.lastExtinctionProbeAt or -math.huge)
            return at<bt or at==bt and(a.restoreDistanceHint<b.restoreDistanceHint
                or a.restoreDistanceHint==b.restoreDistanceHint and a.queuedOrder<b.queuedOrder)
        end
        local first
        for _,entry in ipairs(g.records)do if eligible(entry)and(not first or before(entry,first))then first=entry end end
        if not first then g.nearDebtHintSeen=nil;return end
        local cohort={}
        for _,entry in ipairs(g.records)do
            if entry.group==first.group and eligible(entry)then
                local at=#cohort+1
                for index,prior in ipairs(cohort)do if before(entry,prior)then at=index;break end end
                table.insert(cohort,at,entry)
                if #cohort>M.MAX_ACTIVE_NEAR_COHORT then table.remove(cohort)end
            end
        end
        local queued=0
        for index=#cohort,1,-1 do
            if requestDebtRetry(cohort[index],true,true)or requestExtinction(cohort[index],true)then queued=queued+1 end
        end
        g.nearDebtLastCohort=queued;g.nearDebtCohorts=math.min((g.nearDebtCohorts or 0)+1,1000000)
        -- forceSingleRelease stays on every Identity9 lease. The existing
        -- cleanup pump executes each exact operation separately under its
        -- unchanged per-frame RPC/time and foreground progress limits.
    end
    function self:retireComponent(record,reason)
        if not options.fieldOnly or not g or g.stopping or g.stage~='active'then return false,'inactive/field route'end
        if pending then return false,'logical phase pending'end
        local id=record and record.ownership and record.ownership.identity
        local row=id and g.byAddress[id.address];local entry=row and row[0]
        if not entry or not sameDiscovery(entry.discovery,record)then return false,'component not queued'end
        return retireComponent(entry,reason)
    end
    local function configure(item)
        local mark=g.control;local result=port:configure(g.id,item.object)
        if g.control~=mark then return nil,'cancelled'end
        if not result or result.step<=(item.configStep or 0)then return false,'configuration progress unavailable'end
        item.configStep=result.step
        if result.status=='Verified'then item.configured=true;return true end
        if result.step>=16 then return false,'configuration step cap'end
        return nil,'pending'
    end
    function self:retireRoot(root,reason)
        if pending then return false,'logical phase pending'end
        local state=g and g.rootStates[root]and rootState(root)
        if not state then return false,'root not queued'end
        state.retired=true -- O(1) also cancels captured/uncaptured entries BEFORE groupFor exists
        local group=g and g.byRoot[root]
        if group then retireGroup(group,reason or 'root retired')end
        for _,candidate in ipairs(g and g.groups or{})do
            local linked=candidate.revocationState or g.rootStates[candidate.root]or g.rootStates[candidate.sourceRoot]
            if linked and rootCanonical(linked)==state then retireGroup(candidate,reason or 'source root retired')end
        end
        -- A captured batch suffix may not have reached groupFor()/acquire().
        -- Keep every such token on the existing exact component cleanup path.
        if options.fieldOnly then for _,entry in ipairs(g.records)do
            if not entry.group and(rootCanonical(entry.sourceState)==state
                or entry.nativeState and rootCanonical(entry.nativeState)==state)then
                retireComponent(entry,reason or 'source root retired')
            end
        end end
        return true -- known root's queued work is retired even without a group
    end
    local function advance(entry,auditing)
        entry.started=nil
        if auditing then
            entry.auditQueued=nil;if g.auditActive==entry then g.auditActive=nil end
        else
            g.cursor=g.cursor+1
            g.admissionsSinceAudit=(g.admissionsSinceAudit or 0)+1
            g.admissionsSinceRefresh=(g.admissionsSinceRefresh or 0)+1
            g.admissionsSinceCleanup=(g.admissionsSinceCleanup or 0)+1
            g.areaProgressAt=lastNow
            g.auditDue=not options.fieldOnly or g.admissionsSinceAudit>=M.FIELD_ADMISSIONS_PER_AUDIT
        end
    end
    local function batchEnabled()
        return options.cooperative==true and options.fieldOnly==true and g and g.ready
            and g.ready.componentFieldsBatch==true
    end
    local function captureCohort(first,auditing)
        if not options.fieldOnly or options.cooperative~=true or not g.ready or g.ready.componentCaptureBatch~=true
            or first.batchCaptureFallback then return false end
        local entries,records={first},{first.record}
        local advertised=g.ready.componentCaptureBatchMax
        local limit=finite(advertised)and advertised%1==0 and advertised>=2 and advertised<=4 and advertised or 2
        if not auditing then
            local siblings={}
            for index=g.cursor+1,#g.records do
                local entry=g.records[index]
                if not entry.started and not entry.captured and not entry.retiring and not entry.closed
                    and entry.state=='queued'and entry.sourceRoot==first.sourceRoot and not entry.batchCaptureFallback
                    and sameDiscovery(entry.discovery,entry.record)then
                    local at=#siblings+1
                    for position,other in ipairs(siblings)do if candidateBefore(entry,other)then at=position;break end end
                    table.insert(siblings,at,entry);if #siblings>=limit then table.remove(siblings)end
                end
            end
            -- Only already-discovered siblings of this exact source actor.
            -- Ready advertises a maximum, not a promised consumed prefix.
            for _,entry in ipairs(siblings)do entries[#entries+1]=entry;records[#records+1]=entry.record end
        end
        local mark=g.control;g.captureBatchCalls=math.min((g.captureBatchCalls or 0)+1,1000000)
        local result=port:captureBatch(g.id,records)
        if g.control~=mark then return true end
        local consumed=result and result.consumed or #entries
        if result and result.deferred then g.captureBatchDeferred=math.min((g.captureBatchDeferred or 0)+1,1000000)end
        for index=1,consumed do
            local entry,item=entries[index],result and result.items[index]
            if item and item.fallback then
                entry.batchCaptureFallback=true
                g.captureBatchFallbacks=math.min((g.captureBatchFallbacks or 0)+1,1000000)
            else
                entry.captureAttempts=(entry.captureAttempts or 0)+1;entry.captureRetryAt=nil;entry.captureRetryQueued=nil
                g.captureCalls=math.min(g.captureCalls+1,1000000)
                if item and item.ok then
                    entry.record=item.record;entry.captured=true;entry.nativeState=rootState(item.record.ownership.root,entry.sourceState,item.record)
                    if not entry.nativeState or rootCanonical(entry.nativeState).retired then retireComponent(entry,'native root retired')end
                else
                    g.captureFailures=math.min(g.captureFailures+1,1000000);entry.state='skipped';entry.captureFailedAt=lastNow
                    if not entry.discoveryRecoveryOnly and entry.captureAttempts<M.MAX_CAPTURE_ATTEMPTS then entry.captureRetryAt=lastNow+M.CAPTURE_RETRY_SECONDS end
                end
            end
        end
        if first.state=='skipped'then advance(first,auditing)end
        return true
    end
    local function assign(entry,auditing)
        entry.started=true -- keep this exact continuation until it completes
        if entry.retiring or entry.closed then advance(entry,auditing);return end
        if not auditing and entry.state=='skipped'then advance(entry,false);return end
        local currentRoot=rootCanonical(entry.sourceState)
        if not currentRoot or currentRoot.retired then
            entry.state='skipped';advance(entry,auditing);return
        end
        if not entry.captured then
            if captureCohort(entry,auditing)then return end
            if options.fieldOnly then
                if not sameDiscovery(entry.discovery,entry.record)then
                    entry.captureRetryAt=nil;entry.state='skipped';advance(entry,auditing);return
                end
                entry.captureAttempts=(entry.captureAttempts or 0)+1
                entry.captureRetryAt=nil;entry.captureRetryQueued=nil
            end
            local mark=g.control;g.captureCalls=math.min(g.captureCalls+1,1000000)
            local record=port:capture(g.id,entry.record)
            if g.control~=mark then return end
            if not record then
                g.captureFailures=math.min(g.captureFailures+1,1000000);entry.captureFailedAt=lastNow
                entry.state='skipped'
                if options.fieldOnly and not entry.discoveryRecoveryOnly and entry.captureAttempts<M.MAX_CAPTURE_ATTEMPTS then
                    entry.captureRetryAt=lastNow+M.CAPTURE_RETRY_SECONDS
                end
                advance(entry,auditing);return
            end
            entry.record=record;entry.captured=true;entry.nativeState=rootState(record.ownership.root,entry.sourceState,record)
            if not entry.nativeState or rootCanonical(entry.nativeState).retired then retireComponent(entry,'native root retired');advance(entry,auditing)end
            return
        end
        local group=entry.group
        local localFieldAdoption=options.eventDrivenFields==true and batchEnabled()
        if not group then
            entry.group=groupFor(entry)
            if not entry.group then entry.state='skipped';advance(entry,auditing);return end
            entry.group.records[#entry.group.records+1]=entry
            if not localFieldAdoption then return end
            group=entry.group
        end
        if group.state~='active'then entry.state='skipped';advance(entry,auditing);return end
        if not options.fieldOnly and not group.encoders[entry.tier]then
            local i=tierIndices[entry.tier];local item=group.materials[i]
            if not item then
                item={};group.materials[i]=item;local mark=g.control
                local claim,held,why,value=pool:create(group.owner,{kind='encoder',tier=tierNames[i],rootToken=group.rootToken})
                item.claim=claim;item.object=value and value.object
                if g.control~=mark then return end
                if not held or not item.object then retireGroup(group,why or 'encoder creation')end;return
            end
            if not item.configured then
                local ready,why=configure(item)
                if ready==false then retireGroup(group,why)end;return
            end
            local token=group.adapter:materialToken(item.object)
            if not token or not group.manager:registerEncoder(token)then retireGroup(group,'encoder identity');return end
            group.encoders[entry.tier]=token;return
        end
        if not entry.lease then
            local mark=g.control
            local lease=group.manager:acquire(entry.record)
            if not lease then if options.fieldOnly then retireComponent(entry,'component lease')else retireGroup(group,'component lease')end;return end
            entry.lease=lease
            if options.fieldOnly then g.entriesByLease[lease]=entry end
            if not group.seen[lease]then
                if g.components>=M.MAX_COMPONENTS then if options.fieldOnly then retireComponent(entry,'component cap')else retireGroup(group,'component cap')end;return end
                group.seen[lease]=true;group.leases[#group.leases+1]=lease;g.components=g.components+1
            end
            if g.control~=mark or not localFieldAdoption then return end
            -- These field-route steps only adopt the returned capture and
            -- enqueue a local intent. Keep its siblings within the existing
            -- pure-phase allowance instead of spending three phases per leaf
            -- and sending an incomplete outfit cohort first. ARM still enters
            -- its own native transaction and renews every writer proof.
        end
        if entry.state=='queued'then
            local queued
            if options.fieldOnly then
                if entry.renderChangeRequested then queued=group.manager:requestFieldsRefresh(entry.lease,fieldStencils[entry.tier])
                else queued=group.manager:requestFields(entry.lease,fieldStencils[entry.tier])end
                if queued then entry.renderChangeRequested=nil end
            else queued=group.manager:requestAssign(entry.lease,entry.index,group.encoders[entry.tier])end
            if not queued then if options.fieldOnly then retireComponent(entry,'assignment request')else retireGroup(group,'assignment request')end;return end
            entry.state='assigning'
            if batchEnabled()then
                -- Capture each exact component first, then let sibling tuples
                -- share one native batch. This is bookkeeping, never authority.
                g.fieldAssignments=g.fieldAssignments or{}
                entry.batchAssign=true;entry.batchQueuedPump=g.pump;entry.batchQueuedAt=lastNow
                g.fieldAssignments[#g.fieldAssignments+1]=entry
                advance(entry,auditing)
            end
            return
        end
        local mark=g.control;group.manager:step(entry.lease)
        if g.control~=mark then return end
        local slot=entry.lease.slots[entry.index]
        if options.fieldOnly then
            if not entry.lease.pendingFields then
                if not entry.lease.lastFieldsResult then retireComponent(entry,entry.lease.lastFieldsReason or 'field assignment failed')else entry.state='active';armed(entry);advance(entry,auditing)end
            end
        elseif slot and not slot.pending then
            if not slot.lastResult then retireGroup(group,slot.lastReason or 'assignment failed')else entry.state='active';advance(entry,auditing)end
        end
    end
    local function assignBatch()
        if not batchEnabled()or not g.fieldAssignments then return false end
        local queue={}
        local buckets=options.eventDrivenFields==true and{}or nil
        local byManager=buckets and{}or nil
        for _,entry in ipairs(g.fieldAssignments)do
            if entry.batchAssign and not entry.retiring and not entry.closed and entry.lease
                and entry.lease.pendingFields and(entry.lease.pendingFields.kind=='assign'
                    or options.eventDrivenFields==true and entry.lease.pendingFields.kind=='refresh')
                and entry.group and entry.group.state=='active'then
                queue[#queue+1]=entry
                if buckets then
                    local manager=entry.group.manager;local kind=entry.lease.pendingFields.kind
                    local kinds=byManager[manager];if not kinds then kinds={};byManager[manager]=kinds end
                    local tiers=kinds[kind];if not tiers then tiers={};kinds[kind]=tiers end
                    local bucket=tiers[entry.tier]
                    if not bucket then bucket={first=entry,count=0};tiers[entry.tier]=bucket;buckets[#buckets+1]=bucket end
                    bucket.count=bucket.count+1
                end
            else entry.batchAssign=nil end
        end
        g.fieldAssignments=queue
        local first=queue[1];if not first then return false end
        -- Count the exact tier/action/manager cohort, rather than unrelated
        -- queued faces or clothing. No new capture or entered job is moved.
        -- The oldest sparse cohort keeps its original bounded deadline.
        local compatible=buckets and buckets[1].count or #queue
        if compatible<3 and(g.records[g.cursor]or g.auditCount>0)then
            local wait=g.pump-(first.batchQueuedPump or g.pump)<3
            if g.areaPreparing and g.records[g.cursor]and finite(lastNow)and finite(first.batchQueuedAt)then
                -- Camera checks and old cleanup are not fresh capture progress.
                -- Region collection may span them, with a strict150ms wall
                -- bound so one sparse new body still receives its own tuple.
                wait=lastNow-first.batchQueuedAt<.15
            end
            if wait then
                local ready
                if buckets then
                    -- Buckets retain first-queued order. While the oldest
                    -- sparse cohort collects, an already full one can run.
                    for _,bucket in ipairs(buckets)do if bucket.count>=3 then ready=bucket.first;break end end
                end
                if not ready then return false end
                first=ready
            end
        end
        local cohort,leases={},{}
        for _,entry in ipairs(queue)do
            if #leases<8 and entry.tier==first.tier
                and entry.lease.pendingFields.kind==first.lease.pendingFields.kind
                and entry.group.manager==first.group.manager then
                cohort[#cohort+1]=entry;leases[#leases+1]=entry.lease
            end
        end
        local manager=first.group.manager;local mark=g.control
        if not manager:canBatchFields(leases[1])then manager:step(leases[1])
        else
            local selected,rows={},{}
            for index,lease in ipairs(leases)do
                if manager:canBatchFields(lease)then selected[#selected+1]=lease;rows[#rows+1]=cohort[index]end
            end
            leases,cohort=selected,rows
            local action=leases[1].pendingFields.kind=='refresh'and'refresh'or'arm'
            local result=manager:stepFieldsBatch(leases);countBatch(result,action)
        end
        if g.control~=mark then return true end
        for index,lease in ipairs(leases)do
            local entry=cohort[index]
            if not lease.pendingFields then
                entry.batchAssign=nil
                if lease.lastFieldsResult then entry.state='active';armed(entry)
                else retireComponent(entry,lease.lastFieldsReason or'batch field assignment failed')end
            end
        end
        return true
    end
    local function renderRefresh(now)
        if not options.fieldOnly or not g.ready or g.ready.componentRenderRefresh~=true then return false end
        -- Even a fully correlated zero-prefix deferral parks this optional
        -- queue until its next slot; it cannot monopolize new body admission.
        if now<g.nextRenderBatch then return false end
        local active=g.renderRefreshActive
        if not active then
            if g.auditActive then return false end
            -- Share refresh with work that can actually enter the admission
            -- lane. Unstarted background records pause while foreground
            -- settling is pending; counting them here would make both lanes
            -- wait forever after one to three new foreground admissions.
            if g.admissionsSinceRefresh<4 then
                for index=g.cursor,#g.records do
                    local entry=g.records[index]
                    if not entry.closed and not entry.retiring
                        and(entry.state=='queued'or entry.state=='assigning')
                        and(not entry.background or entry.started or not g.areaPreparing)then return false end
                end
            end
            local kept,first={},nil
            for _,entry in ipairs(g.renderRefreshQueue)do
                if entry.renderRefreshQueued and not entry.retiring and not entry.closed
                    and entry.group and entry.group.state=='active'then
                    kept[#kept+1]=entry
                    if entry.state=='active'and(entry.renderRefreshSettling or areaPeriodicAllowed(now))
                        and not entry.lease.pendingFields and now>=entry.renderRefreshDue
                        and(not first or(entry.distance or math.huge)<(first.distance or math.huge))then first=entry end
                else entry.renderRefreshQueued=nil end
            end
            g.renderRefreshQueue=kept
            if not first then return false end
            active={}
            local function add(entry)
                if #active<3 and entry.tier==first.tier and entry.state=='active'
                    and(entry.renderRefreshSettling or areaPeriodicAllowed(now))
                    and not entry.lease.pendingFields and now>=entry.renderRefreshDue
                    and entry.group.manager:requestFieldsRefresh(entry.lease,fieldStencils[entry.tier])then
                    active[#active+1]=entry
                end
            end
            add(first)
            for _,entry in ipairs(kept)do if entry~=first then add(entry)end end
            if #active==0 then return false end
            local periodic=false;for _,entry in ipairs(active)do if not entry.renderRefreshSettling then periodic=true;break end end
            if g.areaPreparing and periodic then
                g.areaPeriodicAt=now+1;g.areaPeriodicEscapes=math.min((g.areaPeriodicEscapes or 0)+1,1000000)
            end
            g.renderRefreshActive=active;g.admissionsSinceRefresh=0
        end
        local leases={};for _,entry in ipairs(active)do leases[#leases+1]=entry.lease end
        local manager=active[1].group.manager;local mark=g.control
        g.nextRenderBatch=now+M.RENDER_BATCH_SECONDS
        if batchEnabled()and manager:canBatchFields(leases[1])then
            local selected={};for _,lease in ipairs(leases)do if manager:canBatchFields(lease)then selected[#selected+1]=lease end end
            local result=manager:stepFieldsBatch(selected);countBatch(result,'refresh')
        else manager:step(leases[1])end
        if g.control~=mark then return true end
        local pending={}
        for _,entry in ipairs(active)do
            local lease=entry.lease
            if lease.pendingFields then pending[#pending+1]=entry
            else
                entry.renderRefreshQueued=nil
                if lease.lastFieldsResult then
                    entry.renderSettled=true;entry.nextRenderRefresh=now+M.RENDER_REFRESH_SECONDS
                    g.renderRefreshCount=g.renderRefreshCount+1
                else retireComponent(entry,lease.lastFieldsReason or'render refresh failed')end
            end
        end
        g.renderRefreshActive=#pending>0 and pending or nil
        return true
    end
    local function restore(entry)
        if entry.closed then return true,false end
        if entry.extinctionOnly and entry.lease then
            local generation=g;local mark=g.control;g.extinctionProbes=math.min((g.extinctionProbes or 0)+1,1000000)
            local settled=entry.group.manager:settleExtinct(entry.lease)
            entry.extinctionOnly=nil
            if g~=generation then return false end
            if g.control~=mark then
                -- Cancellation cannot turn a delivered exact retirement into
                -- another old-token field request during whole-flight cleanup.
                if settled and entry.group.manager:retire(entry.lease)then closeLease(entry.lease);entry.componentDebt=false end
                return false
            end
            if settled then g.extinctionSettled=math.min((g.extinctionSettled or 0)+1,1000000)end
            return true,settled~=true
        end
        if not entry.lease then
            if not options.fieldOnly or not entry.captured then return true,false end
            if (entry.cleanupBindAttempts or 0)>=M.MAX_ACTIVE_RELEASE_RETRIES then return true,true end
            entry.cleanupBindAttempts=(entry.cleanupBindAttempts or 0)+1
            -- A batch may publish a capture before the ordinary lease exists.
            -- That token still occupies native capacity and needs the same
            -- guarded release/retire ACK as every other captured component.
            local generation=g
            local group=entry.group
            if not group then
                group=groupFor(entry)
                if not group and g.fieldManager then
                    -- A capture can precede the bounded ordinary root table.
                    -- Its release uses the existing manager and charged record,
                    -- without adding a root slot or ordinary admission.
                    group={manager=g.fieldManager,fieldOnly=true,root=entry.record.ownership.root,
                        sourceRoot=entry.sourceRoot,records={},leases={},seen={},state='retiring'}
                end
                if not group then
                    entry.cleanupBindFailed=true;entry.cleanupBindRetryAt=lastNow+M.ACTIVE_RELEASE_RETRY_SECONDS
                    return true,true
                end
                entry.group=group;group.records[#group.records+1]=entry
            end
            local lease=group.manager:acquire(entry.record,true)
            if g~=generation then return false end
            if not lease then
                entry.cleanupBindFailed=true;entry.cleanupBindRetryAt=lastNow+M.ACTIVE_RELEASE_RETRY_SECONDS
                return true,true
            end
            entry.cleanupBindFailed=nil;entry.cleanupBindRetryAt=nil
            entry.lease=lease;entry.cleanupOnlyLease=true;g.entriesByLease[lease]=entry
            if not group.seen[lease]then group.seen[lease]=true;group.leases[#group.leases+1]=lease end
            -- The captured record already charges admission. This poisoned,
            -- release-only binding grants no additional ordinary component.
            return false
        end
        -- A partially failed root may already have retired its healthy
        -- siblings. Their exact verified closure survives the later whole
        -- flight restore; retired tokens cannot perform another release.
        if g.closedLeases[entry.lease]then return true,false end
        local manager=entry.group.manager;local slot=entry.lease.slots[entry.index]
        if options.fieldOnly then
            if entry.lease.pendingFields then
                if g.stopping and entry.lease.pendingFields.kind=='release'and not entry.stopReleaseAttempts then entry.stopReleaseAttempts=1 end
                manager:step(entry.lease);return false
            end
            if entry.state~='restoring'then
                if g.stopping then entry.stopReleaseAttempts=(entry.stopReleaseAttempts or 0)+1 end
                if not manager:requestFieldsRelease(entry.lease)then entry.lease.lastFieldsRetryable=nil;return true,true end
                entry.state='restoring';return false
            end
            if g.stopping and not entry.stopReleaseAttempts then entry.stopReleaseAttempts=1 end
            entry.state='restored';return true,entry.lease.lastFieldsResult~=true
        end
        if slot and slot.pending then manager:step(entry.lease);return false end -- cancels unfinished assign first
        if entry.state~='restoring'then
            if not slot then return true,false end
            if not manager:requestRelease(entry.lease,entry.index)then return true,true end
            entry.state='restoring';return false
        end
        -- A finished release, including an explicit failure, is not retried by
        -- a second outer job. The lease's exact bounded attempts remain intact.
        entry.state='restored';return true,slot.lastResult~=true
    end
    local function requestCleanupBindRetry(entry)
        if not options.fieldOnly or g.stopping or g.stage~='active'or not entry or entry.closed
            or not entry.captured or entry.lease or not entry.cleanupBindFailed or entry.debtRetryQueued
            or (entry.cleanupBindAttempts or 0)>=M.MAX_ACTIVE_RELEASE_RETRIES
            or not finite(entry.cleanupBindRetryAt)or lastNow<entry.cleanupBindRetryAt
            or not(entry.componentDebt or entry.group and entry.group.state=='debt')then return false end
        local state=entry.sourceState and rootCanonical(entry.sourceState)
        if not state or not(entry.retiring or state.retired)then return false end
        -- Only an unbound capture is retried here: the sole operation reached
        -- by acquire is a fresh read-only current(token,true) proof. Existing
        -- field or delivery uncertainty never gains this retry permission.
        entry.debtRetryQueued=true;entry.retiring=true;entry.state='retiring'
        g.componentCleanup[#g.componentCleanup+1]=entry
        return true
    end
    local function deferRestore(entry,debt)
        if debt and options.fieldOnly and entry.lease and entry.lease.lastFieldsRetryable==true
            and(entry.stopReleaseAttempts or 0)<M.MAX_STOP_RELEASE_ATTEMPTS then
            -- The same poisoned lease and native ownership remain intact.
            -- Another exact restoring endpoint is the only next operation.
            entry.state='restoreRetry';g.restoreRetryNext[#g.restoreRetryNext+1]=entry;return false
        end
        return debt
    end
    local function restoreBatch()
        if not batchEnabled()or not g.fieldManager then return false end
        local rows,leases={},{};local index=g.cursor
        while index<=#g.records and #leases<8 do
            local entry=g.records[index];local lease=entry.lease
            if entry.closed or entry.group and entry.group.state=='retired'or not lease and not entry.captured or lease and g.closedLeases[lease]then
                if #leases==0 then g.cursor=index+1 end
            elseif not lease then break -- restore() must first bind the captured cleanup-only token.
            elseif lease.lastFieldsResult==false and(lease.compoundIntent or entry.componentDebt)
                or lease.pendingFields and lease.pendingFields.kind~='release'then break
            else
                if not lease.pendingFields then
                    if entry.state=='restoring'then break end -- ordinary fallback's completed result belongs to restore()
                    if not entry.group.manager:requestFieldsRelease(lease)then break end
                    entry.state='restoring';entry.stopReleaseAttempts=(entry.stopReleaseAttempts or 0)+1
                end
                if not entry.group.manager:canBatchFields(lease)then break end
                rows[#rows+1]=entry;leases[#leases+1]=lease
            end
            index=index+1
        end
        if #leases==0 then return false end
        local mark=g.control;local result=g.fieldManager:stepFieldsBatch(leases);countBatch(result,'release')
        if g.control~=mark then return true end
        for at,lease in ipairs(leases)do
            local entry=rows[at]
            if not lease.pendingFields then
                local debt=lease.lastFieldsResult~=true
                entry.state='restored'
                if not debt and entry.group.manager:retire(lease)then closeLease(lease)
                elseif not debt then debt=true end
                local retained=deferRestore(entry,debt);g.restoreDebt=g.restoreDebt or retained
            end
        end
        -- Only fully completed prefix entries move this restoration cursor.
        -- Fallback/unconsumed exact jobs remain queued for their ordinary lane.
        while g.records[g.cursor]do
            local entry=g.records[g.cursor]
            if entry.closed or entry.state=='restored'or entry.state=='restoreRetry'or not entry.lease and not entry.captured then g.cursor=g.cursor+1
            else break end
        end
        return true
    end
    local function finishComponentCleanup(entry,debt,closed)
        local mark=g.control
        if not debt and not closed and entry.lease then
            debt=not entry.group.manager:retire(entry.lease)
            if g.control~=mark then return false end
            if not debt then closeLease(entry.lease)end
        end
        entry.componentDebt=debt==true;entry.closed=not debt;entry.state=debt and'debt'or'retired'
        entry.debtRetryQueued=nil
        if entry.closed then local at=g.byAddress[entry.discovery.identity.address]
            if at and at[0]==entry then at[0]=nil end -- exact clean record only; debt blocks address reuse
        end
        g.componentCleanupHead=g.componentCleanupHead+1
        if g.componentCleanupHead>#g.componentCleanup then
            g.componentCleanup={};g.componentCleanupHead=1
        elseif g.componentCleanupHead>64 then
            local queue={}
            for index=g.componentCleanupHead,#g.componentCleanup do queue[#queue+1]=g.componentCleanup[index]end
            g.componentCleanup=queue;g.componentCleanupHead=1
        end
        return true
    end
    local function cleanComponent(entry)
        local mark=g.control;local done,debt
        local closed=entry.closed or entry.lease and g.closedLeases[entry.lease]
        if closed then done,debt=true,false else done,debt=restore(entry)end
        if g.control~=mark or not done then return end
        finishComponentCleanup(entry,debt,closed)
    end
    local function cleanComponentBatch()
        if not batchEnabled()or not g.fieldManager then return false end
        local rows,leases={},{}
        for index=g.componentCleanupHead,math.min(#g.componentCleanup,g.componentCleanupHead+2)do
            local entry=g.componentCleanup[index];local lease=entry and entry.lease
            if not lease or entry.closed or g.closedLeases[lease]or entry.group.manager~=g.fieldManager
                or lease.lastFieldsResult==false or lease.pendingFields and lease.pendingFields.kind~='release'then break end
            if not lease.pendingFields then
                if entry.state=='restoring'or not g.fieldManager:requestFieldsRelease(lease)then break end
                entry.state='restoring'
            end
            if not g.fieldManager:canBatchFields(lease)then break end
            rows[#rows+1]=entry;leases[#leases+1]=lease
        end
        if #leases==0 then return false end
        local mark=g.control;local result=g.fieldManager:stepFieldsBatch(leases);countBatch(result,'release')
        if g.control~=mark then return true end
        -- The adapter validates the whole exact consumed prefix first. An
        -- unconsumed/fallback pending job cannot move the cleanup head. Debt
        -- retains the old exact lease and never grants address reuse.
        for index,entry in ipairs(rows)do
            if g.componentCleanup[g.componentCleanupHead]~=entry or leases[index].pendingFields then break end
            if not finishComponentCleanup(entry,leases[index].lastFieldsResult~=true,false)then break end
        end
        return true
    end
    local function cleanGroup(group)
        local c=group.cleanup
        if c.stage=='restore'then
            local entry=group.records[c.cursor]
            if entry then local done,debt=restore(entry);if done then c.cursor=c.cursor+1;c.debt=c.debt or debt end;return end
            c.stage='retire';c.cursor=1;return
        elseif c.stage=='retire'then
            local lease=group.leases[c.cursor]
            if lease then
                if not g.closedLeases[lease]then
                    if group.manager:retire(lease)then closeLease(lease)else c.debt=true end
                end
                c.cursor=c.cursor+1;return
            end
            if group.fieldOnly then group.state=c.debt and 'debt'or 'retired';group.cleanup=nil;return end
            c.stage='neutralize';c.cursor=1;return
        elseif c.stage=='neutralize'then
            local item=group.materials[c.cursor]
            if c.cursor<=4 then
                c.cursor=c.cursor+1
                if item and item.object and not port:neutralize(g.id,item.object)then c.debt=true end;return
            end
            if c.debt then group.state='debt';group.cleanup=nil;return end
            c.stage='release';c.cursor=1;return
        elseif c.stage=='release'then
            local item=group.materials[c.cursor]
            if c.cursor<=4 then
                if item and item.claim then pool:release(item.claim);if pool:status(item.claim)~=nil then group.state='debt';group.cleanup=nil;return end end
                c.cursor=c.cursor+1;return
            end
            group.manager:abandon();pool:abandon(group.owner);group.owner=nil;group.state='retired';group.cleanup=nil
        end
    end
    local function phase(now)
        local stage=g.stage
        if stage=='begin'then
            local mark=g.control;g.beginAttempted=true
            local preparing=g.prepareNext==true
            local ready,why
            if preparing then ready,why=port:prepareStep(g.id)else ready,why=port:begin(g.id)end
            if g.control~=mark then return end
            if not ready then g.reason=why;g.stage='unavailable';return end
            if ready.status=='Pending'then
                if options.cooperative==true and options.fieldOnly==true and ready.scheduleBurst==2 then g.scheduleBurst=true end
                -- A current correlated RPC may defer the same cold unit at
                -- a native resource floor. Equal progress grants no readiness.
                if ready.step<g.bootstrapProgress then g.reason='native bootstrap progress replay';g.stage='unavailable';return end
                if ready.step>g.bootstrapProgress then g.prepareClosed=nil end
                -- A false boundary selects ordinary Begin. Only the verified
                -- scheduling capability may dispatch that fresh guarded call
                -- in this pump; another preparation request still cannot run.
                g.prepareNext=options.cooperative==true and options.fieldOnly==true and(not preparing or ready.prepareOnly==true)
                g.bootstrapProgress=ready.step;return
            end
            if options.cooperative==true and options.fieldOnly==true and ready.componentFieldsBatch==true then g.scheduleBurst=true end
            g.ready=ready;g.archiveRemaining=ready.quarantineArchiveCount or 0;g.nextArchiveReclaim=now
            if ready.quarantineReclaim==true then quarantinedFieldDebt=g.archiveRemaining end
            g.owner=pool:newOwner(g.id..'-materials')
            if not g.owner then stop('material owner cap');return end
            g.stage='create';return
        elseif stage=='create'then
            local item=g.pp;local mark=g.control
            local claim,held,why,value=pool:create(g.owner,{kind='compositor'})
            item.claim=claim;item.object=value and value.object -- record even if a callback cancelled
            if g.control~=mark then return end
            if not claim and why=='bounded allocation deferred'then return end
            if not held or not item.object then stop(why or 'material creation');return end
            g.stage='configurePP';return
        elseif stage=='configurePP'then
            local ready,why=configure(g.pp)
            if ready==false then stop(why)elseif ready==true then g.stage='armed'end;return
        elseif stage=='cameraStage'then
            g.cameraAttempted=true;local mark=g.control
            local ok,why=port:camera(g.id,'stage',g.pp.object,0)
            if g.control~=mark then return end
            if not ok then stop(why or 'camera stage')else g.stage='cameraActivate'end;return
        elseif stage=='cameraActivate'then
            local mark=g.control;local ok,why=port:camera(g.id,'activate',g.pp.object,g.mode)
            if g.control~=mark then return end
            if not ok then stop(why or 'camera activate')else
                g.stage='active';port.ordinaryAllowed=true
                if options.eventDrivenFields==true then g.lastCameraAudit=lastNow;g.nextAudit=lastNow+M.EVENT_CAMERA_SECONDS end
            end;return
        elseif stage=='active'then
            if g.selectedMode and g.selectedMode~=g.mode then
                local mode,mark=g.selectedMode,g.control
                g.paletteInFlight=true
                local ok,why=port:camera(g.id,'activate',g.pp.object,mode)
                if g.control~=mark then return end
                g.paletteInFlight=nil
                if ok then g.mode=mode else stop(why or 'camera palette change')end
                return
            end
            if now>=g.nextAudit then
                local mark=g.control;local ok,why=port:camera(g.id,'verify',g.pp.object,g.mode)
                if g.control~=mark then return end
                local interval=options.eventDrivenFields==true and M.EVENT_CAMERA_SECONDS or g.areaPreparing and M.AREA_CAMERA_SECONDS or .1
                -- The phase may have yielded on an earlier EngineTick. Base
                -- the unchanged interval on this completion's admitted tick.
                g.lastCameraAudit=lastNow;g.nextAudit=lastNow+interval
                if not ok then stop(why or 'camera drift')end;return
            end
            local fault=pool:takeFault();if fault then stop(fault.reason or 'retention fault');return end
            if pool:stats().debt>0 then pool:step();return end
            if #g.collisionRetryQueue>0 then
                local entry=table.remove(g.collisionRetryQueue,1);entry.collisionRetryRequested=nil
                requestDebtRetry(entry,true,true)
            end
            if g.archiveOrdinaryTurn then
                -- One ordinary scheduler phase follows each archive phase,
                -- even when a slow callback made both timers overdue again.
                g.archiveOrdinaryTurn=nil
            elseif options.fieldOnly and g.ready.quarantineReclaim==true and g.archiveRemaining>0 and now>=g.nextArchiveReclaim then
                g.archiveOrdinaryTurn=true
                local mark=g.control;local result=port:reclaimArchive(g.id)
                if g.control~=mark then return end
                g.nextArchiveReclaim=lastNow+M.ARCHIVE_RECLAIM_SECONDS
                if result then g.archiveRemaining=result.remaining;quarantinedFieldDebt=result.remaining
                    g.archiveReclaimed=(g.archiveReclaimed or 0)+(result.reclaimed and 1 or 0);g.archiveActiveOwned=result.activeOwned end
                return -- one read-only maintenance request in the EXISTING bounded scheduler
            end
            queueNearDebtRetries(now)
            local groupCleanup
            for _,group in ipairs(g.groups)do if group.cleanup then groupCleanup=group;break end end
            local cleanup=g.componentCleanup[g.componentCleanupHead]
            if groupCleanup or cleanup then
                -- A departed area's many exact releases must not hold the
                -- next area's body admission behind its entire cleanup tail.
                -- Alternate bounded Lua phases, leaving every entered native
                -- continuation intact and the one-RPC pump unchanged.
                local ordinary=g.records[g.cursor]~=nil or g.auditActive~=nil or g.auditCount>0
                    or g.renderRefreshActive~=nil or #g.renderRefreshQueue>0
                local freshArea=options.fieldOnly and g.areaPreparing and g.records[g.cursor]~=nil
                local occupied=0
                if #g.records>=M.MAX_COMPONENTS then
                    -- Historical closed rows are compacted on the next offer;
                    -- they do not require draining every remaining old lease.
                    for _,entry in ipairs(g.records)do if not entry.closed then occupied=occupied+1 end end
                end
                local capacityPressure=occupied>=M.MAX_COMPONENTS
                local areaCleanup=freshArea and(capacityPressure
                    or(g.admissionsSinceCleanup or 0)>=M.AREA_FRESH_ADMISSIONS_PER_CLEANUP
                    or(g.streamingAreaPhases or 0)>=M.AREA_PHASES_PER_CLEANUP)
                if not options.fieldOnly or not ordinary or freshArea and areaCleanup
                    or not freshArea and not g.streamingOrdinaryTurn then
                    g.streamingOrdinaryTurn=true
                    g.admissionsSinceCleanup=0;g.streamingAreaPhases=0
                    if groupCleanup then cleanGroup(groupCleanup)
                    elseif not cleanComponentBatch()then cleanComponent(cleanup)end
                    return
                end
                if freshArea then g.streamingAreaPhases=(g.streamingAreaPhases or 0)+1 end
                g.streamingOrdinaryTurn=false
            end
            if options.fieldOnly then
                g.nextDebtRetry=g.nextDebtRetry or now+M.ACTIVE_RELEASE_RETRY_SECONDS
                if now>=g.nextDebtRetry then
                    g.nextDebtRetry=now+M.ACTIVE_RELEASE_RETRY_SECONDS
                    local count=#g.records
                    for _=1,count do
                        g.debtRetryCursor=(g.debtRetryCursor or 0)%count+1
                        local old=g.records[g.debtRetryCursor]
                        if requestCleanupBindRetry(old)or requestDebtRetry(old,false,true)or requestExtinction(old,false)then
                            -- Same immutable lease, restoring endpoint only.
                            -- One backed-off retry shares the existing queue
                            -- and one-RPC pump, never ordinary admission.
                            return
                        end
                    end
                end
            end
            if assignBatch()then return end
            if renderRefresh(now)then return end
            if g.auditActive then assign(g.auditActive,true);return end
            local entry=g.records[g.cursor]
            if(g.auditDue or not entry)and g.auditCount>0 then
                local audit=g.auditQueue[g.auditHead];g.auditQueue[g.auditHead]=nil
                g.auditHead=g.auditHead%M.MAX_RECORDS+1;g.auditCount=g.auditCount-1;g.auditDue=false;g.admissionsSinceAudit=0
                if audit and audit.auditQueued and audit.state=='queued'
                    and (audit.group and audit.group.state=='active'or audit.captureRetryQueued and captureRetryCurrent(audit))then
                    g.auditActive=audit;assign(audit,true)
                elseif audit then audit.auditQueued=nil end
                return
            end
            g.auditDue=false
            if options.fieldOnly and entry and not entry.started and entry.state=='queued'then
                local chosen=g.cursor
                -- Four nearest jobs, then the oldest queued job. This uses
                -- cached discovery distances only and cannot preempt a lease.
                if(g.priorityTurns or 0)<4 then
                    for index=g.cursor+1,#g.records do local candidate=g.records[index]
                        if candidate.state=='queued'and not candidate.started and candidateBefore(candidate,g.records[chosen])then chosen=index end
                    end
                    g.priorityTurns=(g.priorityTurns or 0)+1
                else
                    for index=g.cursor+1,#g.records do local candidate=g.records[index]
                        if candidate.state=='queued'and not candidate.started
                            and(candidate.background~=g.records[chosen].background and not candidate.background
                                or candidate.background==g.records[chosen].background and candidate.queuedOrder<g.records[chosen].queuedOrder)then chosen=index end
                    end
                    g.priorityTurns=0
                end
                if chosen~=g.cursor then
                    g.records[g.cursor],g.records[chosen]=g.records[chosen],entry
                    entry.position=chosen;entry=g.records[g.cursor];entry.position=g.cursor
                end
            end
            -- Terminal rows still use assign's existing local advance. Parking
            -- them here would also strand live foreground work behind them.
            if entry and entry.background and not entry.started and g.areaPreparing
                and not(entry.closed or entry.retiring or entry.state=='skipped')then return end
            if entry then assign(entry,false)end;return
        elseif stage=='cameraStop'then
            local mark=g.control;local ok,why=port:camera(g.id,'remove',g.pp.object,0)
            if g.control~=mark then return end
            g.cameraRemoved=ok==true;g.cameraStopReason=not ok and why or nil
            -- A failed removal never acknowledges cleanup. Continue exact
            -- field restoration and let the ordinary final remove gate retry
            -- under the existing native bounded cleanup contract.
            g.stage='restore';return
        elseif stage=='restore'then
            if options.fieldOnly then
                -- Closed history contains no remaining work or authority.
                -- Skip the fixed <=512 local records without spending a new
                -- frame per eight entries; actual releases still yield once.
                while g.records[g.cursor]do
                    local entry=g.records[g.cursor]
                    if entry.closed or entry.group and entry.group.state=='retired'then g.cursor=g.cursor+1
                    elseif (entry.componentDebt or entry.group and entry.group.state=='debt')and entry.lease
                        and entry.lease.lastFieldsResult==false and entry.lease.compoundIntent then
                        -- Active streaming cleanup already attempted this
                        -- exact lease. Preserve it for terminal quarantine;
                        -- do not repeat hundreds of known failed RPCs at exit.
                        if entry.stopDebtRechecked then break end
                        if(g.stopDebtRechecks or 0)<M.MAX_STOP_DEBT_RECHECKS then
                            entry.stopDebtRechecked=true;g.stopDebtRechecks=(g.stopDebtRechecks or 0)+1
                            entry.stopReleaseAttempts=math.max(entry.stopReleaseAttempts or 0,M.MAX_STOP_RELEASE_ATTEMPTS-1);break
                        end
                        g.restoreDebt=true;g.cursor=g.cursor+1
                    else break end
                end
            end
            if restoreBatch()then return end
            local entry=g.records[g.cursor]
            if entry then
                if entry.group and entry.group.state=='retired'then g.cursor=g.cursor+1;return end
                local done,debt=restore(entry);if done then
                    g.cursor=g.cursor+1;local retained=deferRestore(entry,debt);g.restoreDebt=g.restoreDebt or retained
                end;return
            end
            if options.fieldOnly and #g.restoreRetryNext>0 then
                g.restoreRetries=g.restoreRetryNext;g.restoreRetryNext={};g.restoreRetryCursor=1
                g.restoreRetryPump=g.pump+1;g.stage='restoreRetry';return
            end
            g.stage='retire';g.groupCursor=1;g.leaseCursor=1;return
        elseif stage=='restoreRetry'then
            if g.pump<g.restoreRetryPump then return end
            local entry=g.restoreRetries[g.restoreRetryCursor]
            if entry then
                local done,debt=restore(entry)
                if done then
                    g.restoreRetryCursor=g.restoreRetryCursor+1;local retained=deferRestore(entry,debt);g.restoreDebt=g.restoreDebt or retained
                end
                return
            end
            if #g.restoreRetryNext>0 then
                g.restoreRetries=g.restoreRetryNext;g.restoreRetryNext={};g.restoreRetryCursor=1;g.restoreRetryPump=g.pump+1
            else g.restoreRetries={};g.stage='retire';g.groupCursor=1;g.leaseCursor=1 end
            return
        elseif stage=='retire'then
            if options.fieldOnly then
                -- All native releases already completed. These exact local
                -- claim checks cannot issue a native request while cancelled.
                for _,group in ipairs(g.groups)do
                    if group.state~='retired'then for _,lease in ipairs(group.leases)do
                        if not g.closedLeases[lease]and not group.manager:retire(lease)then g.restoreDebt=true end
                    end end
                end
                g.stage='neutralize';g.groupCursor=1;g.cursor=1;return
            end
            local group=g.groups[g.groupCursor]
            if not group then g.stage='neutralize';g.groupCursor=1;g.cursor=1;return end
            if group.state=='retired'then g.groupCursor=g.groupCursor+1;g.leaseCursor=1;return end
            local lease=group.leases[g.leaseCursor]
            if lease then
                if not g.closedLeases[lease]and not group.manager:retire(lease)then g.restoreDebt=true end
                g.leaseCursor=g.leaseCursor+1
            else
                g.groupCursor=g.groupCursor+1;g.leaseCursor=1
            end;return
        elseif stage=='neutralize'then
            if options.fieldOnly then g.encodersNeutralized=true;g.stage='cameraRemove';return end
            local group=g.groups[g.groupCursor]
            if not group then g.encodersNeutralized=not g.neutralDebt;g.stage='cameraRemove';return end
            if group.state=='retired'or group.fieldOnly then g.groupCursor=g.groupCursor+1;g.cursor=1;return end
            local i=g.cursor
            if i>4 then g.groupCursor=g.groupCursor+1;g.cursor=1;return end
            local item=group.materials[i];g.cursor=i+1
            if item and item.object then
                local mark=g.control;local ok=port:neutralize(g.id,item.object)
                if g.control~=mark then return end
                if not ok then g.neutralDebt=true end
            end;return
        elseif stage=='cameraRemove'then
            -- Mode0/raw scene alone is NOT a surface restore. Do not remove
            -- the compositor while any owned encoder could still be marked.
            if g.neutralDebt then g.stage='debt';return end
            if g.cameraAttempted and not g.cameraRemoved then
                local mark=g.control;local ok=port:camera(g.id,'remove',g.pp.object,0)
                if g.control~=mark then return end
                if not ok then g.stage='debt';g.reason='camera row debt';return end
            end
            g.cameraRemoved=true
            if g.restoreDebt and not options.fieldOnly then g.stage='debt';return end
            g.stage='release';g.groupCursor=1;g.cursor=1;return
        elseif stage=='release'then
            if options.fieldOnly then
                for _,group in ipairs(g.groups)do group.state='retired' end
                g.groupCursor=#g.groups+1
            end
            local group=g.groups[g.groupCursor]
            if group then
                if group.state=='retired'then g.groupCursor=g.groupCursor+1;g.cursor=1;return end
                if group.fieldOnly then group.state='retired';g.groupCursor=g.groupCursor+1;return end
                local item=group.materials[g.cursor]
                if g.cursor<=4 then
                    if item and item.claim then
                        local mark=g.control;pool:release(item.claim);if g.control~=mark then return end
                        if pool:status(item.claim)~=nil then g.stage='debt';g.reason='root encoder claim debt';return end
                    end
                    g.cursor=g.cursor+1;return
                end
                group.manager:abandon();pool:abandon(group.owner);group.owner=nil;group.state='retired'
                g.groupCursor=g.groupCursor+1;g.cursor=1;return
            end
            if g.fieldManager and not g.fieldsReleased then g.fieldManager:abandon();g.fieldsReleased=true;return end
            local item=not g.ppReleased and g.pp or nil
            if item then
                if item.claim then
                    local mark=g.control
                    pool:release(item.claim)
                    if g.control~=mark then return end
                    if pool:status(item.claim)~=nil then g.stage='debt';g.reason='private claim debt';return end
                end
                g.ppReleased=true;return
            end
            if g.owner then pool:abandon(g.owner);g.owner=nil end
            g.stage='drain';return
        elseif stage=='archiveReclaim'then
            local mark=g.control;local result=port:reclaimArchive(g.id)
            if g.control~=mark then return end
            if not result then g.stage='debt';g.reason='native archive reclaim unavailable';return end
            g.archiveRemaining=result.remaining;quarantinedFieldDebt=result.remaining;g.archiveActiveOwned=result.activeOwned
            g.archiveReclaimBudget=math.max(0,g.archiveReclaimBudget-result.inspected)
            g.archiveReclaimed=(g.archiveReclaimed or 0)+(result.reclaimed and 1 or 0)
            if result.reclaimed then g.stage='drain'
            elseif result.inspected==0 or g.archiveReclaimBudget==0 then g.stage='debt';g.reason='native archive retained; extinction unproved'end
            return
        elseif stage=='drain'or stage=='abandoned'then
            local st=pool:stats()
            if st.claims>0 or st.debt>0 then pool:step();return end
            if st.quarantined>0 then g.stage='debt';g.reason='quarantined retention';return end
            local mark=g.control;local detached=g.restoreDebt and options.fieldOnly and g.cameraRemoved==true
            local ok,count
            if detached then
                ok,count=port:quarantine(g.id)
                if g.control~=mark then return end
                if not ok and g.ready.quarantineReclaim==true and not g.quarantineReplayAttempted then
                    -- Native can replay only its exact completed nonclean tuple.
                    -- One lost reply must not force a clean-end reinterpretation.
                    g.quarantineReplayAttempted=true
                    ok,count=port:quarantine(g.id)
                    if g.control~=mark then return end
                end
                if not ok and g.ready.quarantineReclaim==true then
                    -- A clean end can succeed only if the native ledger is truly empty.
                    -- It cannot erase a completed nonclean archival or any real debt.
                    ok=port:finish(g.id,false)
                    if g.control~=mark then return end
                    if ok then detached=false;count=nil
                    elseif g.ready.quarantineReclaim==true then
                        if not g.archiveReclaimStarted then
                            g.archiveReclaimStarted=true;g.archiveReclaimBudget=math.min(M.MAX_ARCHIVE_RECLAIM_STEPS,g.archiveRemaining)
                        end
                        if g.archiveReclaimBudget>0 then g.stage='archiveReclaim';return end
                    end
                end
            else ok=port:finish(g.id,stage=='abandoned')end
            if g.control~=mark then return end
            if ok then
                if detached then quarantinedFieldDebt=quarantinedFieldDebt+count end
                lastCleanup={empty=false,neutralized=g.encodersNeutralized==true,rowRemoved=g.cameraRemoved==true,quarantined=detached==true,quarantinedCount=detached and count or 0}
                g=nil;port:detach()
            else g.stage='debt';g.reason='native generation debt'end;return
        end
    end
    local function cooperativePhase(now)
        local burstStarted=clock()
        if not pending then pending={worker=coroutine.create(function()
            local function coalesces()
                return options.fieldOnly and g and(not g.stopping and g.stage=='active'
                    or not g.stopping and g.scheduleBurst and(g.stage=='begin'or g.stage=='create'or g.stage=='configurePP'
                        or g.stage=='cameraStage'or g.stage=='cameraActivate')
                    or g.stopping and stoppingPhases[g.stage]==true)
            end
            for _=1,M.MAX_PURE_PHASES do
                local generation,control,coalesce=g,g.control,coalesces()
                phase(pending.now)
                -- Bound field-route bookkeeping during admission and cleanup.
                -- A callback cancellation ends this phase's remaining budget;
                -- native requests still yield before each bounded dispatch.
                if not coalesce or g~=generation or g.control~=control or not coalesces()then return end
            end
        end),resumes=0}end
        local current=pending;current.now=now
        local function resume(...)
            current.resumes=current.resumes+1
            if current.resumes>M.MAX_PHASE_RESUMES then return false,'logical phase resume cap'end
            local result=table.pack(coroutine.resume(current.worker,...))
            if not result[1]then return false,tostring(result[2])end
            if coroutine.status(current.worker)=='dead'then pending=nil;return true end
            if not port:isRequest(result[2],result[3],result[4])then return false,'unexpected logical phase yield'end
            current.request={result[2],result[3],result[4]};return true
        end
        if not current.request then local ok,why=resume();if not ok then return false,why end end
        -- Only a verified current native capability permits two serial RPCs
        -- on this registered caller state. Both retain the same Host frame
        -- counters; no second native scope survives the intervening resume.
        local allowance=g.scheduleBurst and 2 or batchEnabled()and(g.stage=='active'or g.stopping)and 2 or 1
        local prepared=false
        for rpc=1,allowance do
            if not pending or not current.request then break end
            if current.request[2]=='generationPrepare'and prepared then break end
            if rpc>1 and options.fieldOnly and g and not g.stopping and g.stage=='active'then
                local finished=clock();local elapsed=finite(burstStarted)and finite(finished)and finished-burstStarted or nil
                -- Soft scheduling only: never interrupt a native call or
                -- discard its next exact request. Slow active work continues
                -- on the next EngineTick with all ownership/debt intact.
                if not finite(elapsed)or elapsed<0 or elapsed>=M.ACTIVE_SECOND_RPC_SECONDS then break end
            end
            local request=current.request;current.request=nil
            if request[2]=='generationPrepare'then prepared=true end
            -- Runs on the registered caller Lua state. Each C invocation
            -- finishes its native scope before any coroutine resume/yield.
            local generation,control=g,g and g.control
            local result=table.pack(port:dispatchRequest(table.unpack(request,1,3)))
            if pending~=current then return true end -- pure abandonment during a callback
            local ok,why=resume(table.unpack(result,1,result.n));if not ok then return false,why end
            if g~=generation or not g or g.control~=control then break end
        end
        return true
    end
    function self:step(scope,now)
        if busy then stop('scheduler reentry');return false,'reentry'end
        if not finite(now)or lastNow and now<lastNow then return false,'monotonic time required'end
        lastNow=now
        if not g then return false,'idle'end
        g.pump=(g.pump or 0)+1 -- scheduler separation only; never native frame authority
        if options.cooperative and(g.stage=='abandoned'or g.stage=='debt')then return false,g.stage end
        if g.stage~='abandoned'and(scope==nil or scope.epoch~=g.epoch or scope.targetProfile~=g.profile)then
            self:abandon('epoch/profile changed');return false,'abandoned'
        end
        if not port:setScope(scope)then return false,'fresh native scope required'end
        recoverDiscovery() -- one pure recovery admission only at a completed local boundary
        busy=true
        local ok,why
        if options.cooperative then
            local invoked;invoked,ok,why=pcall(cooperativePhase,now)
            if not invoked then ok,why=false,ok end
        else ok,why=pcall(phase,now)end
        busy=false
        if not ok then
            if options.cooperative then self:abandon('logical phase failure: '..tostring(why));g.stage='debt'
            else stop('scheduler exception')end
            return false,tostring(why)
        end
        return true,g and g.stage or 'idle'
    end
    function self:canPrepare()
        return options.cooperative==true and options.fieldOnly==true and not busy and g~=nil
            and not g.stopping and g.stage=='begin'and g.beginAttempted==true
            and not g.prepareClosed and pending==nil
    end
    function self:prepare(scope)
        if not self:canPrepare()then return nil,'prepare ineligible'end
        if type(scope)~='table'or scope.epoch~=g.epoch or scope.targetProfile~=g.profile
            or not port:setScope(scope)then return nil,'fresh prepare scope required'end
        local generation,control=g,g.control
        busy=true;local invoked,value,why=pcall(port.prepare,port,g.id);busy=false
        if g~=generation or g.control~=control or g.stopping then return nil,'preparation cancelled'end
        if not invoked or not value or value.step<g.bootstrapProgress then
            g.stage='unavailable';g.reason=why or'prepare-only outcome/schema/progress';return nil,g.reason
        end
        g.bootstrapProgress=value.step
        if value.scheduleBurst==2 then g.scheduleBurst=true end
        g.prepareNext=value.prepareOnly==true
        if not value.prepareOnly then g.prepareClosed=true end
        return value
    end
    function self:tick(scope,now,allowance)
        allowance=allowance or 4
        if not finite(allowance)or allowance%1~=0 or allowance<1 or allowance>M.MAX_STEPS then return false,'phase allowance'end
        if options.cooperative then allowance=1 end -- one scheduler pump; verified native capability may admit two serial RPCs
        local start=clock();if not finite(start)then return false,'clock'end
        local count=0
        for _=1,allowance do
            local elapsed=clock()-start;if not finite(elapsed)or elapsed<0 or elapsed>=.001 then break end
            local ok=self:step(scope,now);if not ok then break end;count=count+1
        end
        return count>0,count
    end
    function self:status()
        local st=pool:stats()
        local used=occupancy()
        local rootDebt,assignedSlots,componentDebt,batchPending,skipped,exhausted,closed,retiring,refreshPending,settlePending,periodicPending=0,0,0,0,0,0,0,0,0,0,0
        for _,group in ipairs(g and g.groups or{})do if group.state=='debt'then rootDebt=rootDebt+1 end end
        for _,record in ipairs(g and g.records or{})do
            if record.state=='active'then assignedSlots=assignedSlots+1 end
            if record.componentDebt then componentDebt=componentDebt+1 end
            if record.state=='skipped'then skipped=skipped+1;if(record.captureAttempts or 0)>=M.MAX_CAPTURE_ATTEMPTS or record.discoveryRecoveryOnly then exhausted=exhausted+1 end end
            if record.closed then closed=closed+1 elseif record.retiring then retiring=retiring+1 end
            if record.renderRefreshQueued then
                refreshPending=refreshPending+1
                if record.renderRefreshSettling then settlePending=settlePending+1 else periodicPending=periodicPending+1 end
            end
        end
        for _,entry in ipairs(g and g.fieldAssignments or{})do if entry.batchAssign then batchPending=batchPending+1 end end
        return {state=g and g.stage or 'idle',reason=g and g.reason,generation=g and g.id,mode=g and g.mode,
            archiveRemaining=g and g.archiveRemaining or quarantinedFieldDebt,archiveReclaimed=g and g.archiveReclaimed or 0,
            archiveActiveOwned=g and g.archiveActiveOwned or nil,
            active=g~=nil and g.stage=='active',palettePending=g~=nil and
                (g.paletteInFlight==true or g.selectedMode~=nil and g.selectedMode~=g.mode),
            records=g and #g.records or 0,groups=g and #g.groups or 0,
            fieldOnly=options.fieldOnly==true,eventDrivenFields=options.eventDrivenFields==true,
            backgroundRootLimit=backgroundRootLimit,backgroundPartLimit=backgroundPartLimit,components=g and g.components or 0,
            liveRecords=used.liveRecords,liveRoots=used.liveRoots,backgroundRecords=used.backgroundRecords,backgroundRoots=used.backgroundRoots,
            foregroundPendingRecords=used.foregroundPendingRecords,foregroundSettling=used.foregroundSettling,
            cursor=g and g.cursor or 0,pendingRecords=g and math.max(0,#g.records-g.cursor+1)+batchPending or 0,pendingBatchFields=batchPending,
            pendingAudits=g and(g.auditCount+(g.auditActive and 1 or 0))or 0,
            renderRefreshes=g and g.renderRefreshCount or 0,pendingRenderRefreshes=refreshPending,
            areaPreparing=g~=nil and g.areaPreparing==true,pendingSettlingRefreshes=settlePending,pendingPeriodicRefreshes=periodicPending,
            areaPeriodicEscapes=g and g.areaPeriodicEscapes or 0,
            captureCalls=g and g.captureCalls or 0,captureFailures=g and g.captureFailures or 0,
            captureBatchCalls=g and g.captureBatchCalls or 0,captureBatchFallbacks=g and g.captureBatchFallbacks or 0,
            captureBatchDeferred=g and g.captureBatchDeferred or 0,
            discoveryRecoveryAdmissions=g and g.discoveryRecoveryAdmissions or 0,
            extinctionProbes=g and g.extinctionProbes or 0,extinctionSettled=g and g.extinctionSettled or 0,
            collisionRestorePriorities=g and g.collisionRestorePriorities or 0,
            skippedRecords=skipped,exhaustedCaptures=exhausted,closedRecords=closed,retiringRecords=retiring,
            fieldBatchCalls=g and g.fieldBatchCalls or 0,fieldBatchItems=g and g.fieldBatchItems or 0,
            fieldBatchFallbacks=g and g.fieldBatchFallbacks or 0,fieldBatchFailures=g and g.fieldBatchFailures or 0,
            fieldBatchDeferred=g and g.fieldBatchDeferred or 0,fieldBatchNoOutcome=g and g.fieldBatchNoOutcome or 0,
            lastBatchFailure=g and g.lastBatchFailure or nil,
            groupSerial=g and g.groupSerial or 0,groupCapSkips=g and g.groupCapSkips or 0,
            claims=st.claims,cells=st.cells,cleanupDebt=st.debt,quarantined=st.quarantined,
            bootstrapRetentionOnly=g~=nil and g.stage=='debt' and g.reason=='quarantined retention'
                and not g.cameraAttempted and g.cameraRemoved==true and g.encodersNeutralized==true
                and st.claims==0 and st.debt==0 and st.quarantined==1,
            rootCleanupDebt=rootDebt,encodersNeutralized=g~=nil and g.encodersNeutralized==true or g==nil and lastCleanup~=nil and lastCleanup.neutralized==true,
            componentCleanupDebt=componentDebt,pendingComponentCleanup=g and math.max(0,#g.componentCleanup-g.componentCleanupHead+1)or 0,
            componentRetirements=g and g.componentRetirements or 0,
            lastRootFailure=g and g.lastRootFailure or nil,rootRetirements=g and g.rootRetirements or 0,assignedSlots=assignedSlots,
            cameraRowRemoved=g~=nil and g.cameraRemoved==true or g==nil and lastCleanup~=nil and lastCleanup.rowRemoved==true,
            cleanupAcknowledged=g==nil and lastCleanup~=nil and not lastCleanup.quarantined,
            detachedAcknowledged=g==nil and lastCleanup~=nil and lastCleanup.quarantined==true,
            quarantinedFieldDebt=g==nil and lastCleanup and lastCleanup.quarantinedCount or 0,quarantineLedgerDebt=quarantinedFieldDebt,
            emptyGeneration=g==nil and lastCleanup~=nil and lastCleanup.empty==true,
            bootstrapProgress=g and g.bootstrapProgress or 0,
            logicalPhasePending=pending~=nil,logicalPhaseResumes=pending and pending.resumes or 0,cooperative=options.cooperative==true,
            pendingOperation=pending and pending.request and pending.request[2]or nil,
            nativeProviderSupplied=port.available,
            -- Explicit production discovery policy only. It permits advisory
            -- queueing while Pending, never capture, readiness or field work.
            nativeCandidateQueue=options.fieldOnly==true and options.nativeCandidateQueue==true,
            nativeComponentCapture=options.fieldOnly==true and g~=nil and g.ready~=nil
                and g.ready.writerPermission=='Verified'and g.ready.ready==true,renderedThermalVerified=false}
    end
    return self
end
return M
