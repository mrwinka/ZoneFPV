-- Long-running, fully charged native access catches retired generations
-- waiting behind one busy standalone audit for every currently live mesh.
ZONEFPV_VISION_FIXTURE_ONLY=true
local fixture=dofile('tests/vision_test.lua')
ZONEFPV_VISION_FIXTURE_ONLY=nil
local vision=fixture.vision
local nativeTime,nativeDepth,accounting=0,0,false
local nativeCost=.000004
local wrapped=setmetatable({},{__mode='k'})
local function charge()
    if accounting and nativeDepth==0 then nativeTime=nativeTime+nativeCost end
end
local function wrap(data)
    if wrapped[data]then return wrapped[data]end
    if data.IsValid then
        data.HasAnyFlags=data.HasAnyFlags or function()return false end
        data.IsBeingDestroyed=data.IsBeingDestroyed or function()return false end
        data.IsActorBeingDestroyed=data.IsActorBeingDestroyed or function()return false end
    end
    local proxy={};wrapped[data]=proxy
    return setmetatable(proxy,{
        __index=function(_,key)
            charge();local value=data[key]
            if type(value)~='function'then return value end
            return function(...)
                charge();nativeDepth=nativeDepth+1
                local result=table.pack(pcall(value,...));nativeDepth=nativeDepth-1
                if not result[1]then error(result[2],0)end
                return table.unpack(result,2,result.n)
            end
        end,
        __newindex=function(_,key,value)data[key]=value end,
        __len=function()charge();return #data end,
    })
end
fixture.wrapNatives(wrap)
vision.clock=function()return nativeTime end
vision.WORK_STEPS=0
local state,post=fixture.session();assert(vision.apply(state,9,fixture.log))
for frame=1,5 do vision.update(state,frame/24.4)end
local bodies,retired,staleSetterAttempts={},{},0
local function replaceComponents(row,initial)
    -- The root itself must be charged too; fixture.object was exported
    -- before wrapNatives replaced the fixture's internal object factory.
    local root=wrap(fixture.object({owner=row.entry.actor}))
    function root:GetOwner()return self.owner end
    function root:GetWorld()return self.owner:GetWorld()end
    function root:GetNumChildrenComponents()return 0 end
    row.entry.actor.RootComponent=root;row.root=root;row.meshes={};row.sources={}
    for index=1,8 do
        local mesh,source
        if initial and index==1 then mesh,source=row.body,row.source
        else
            mesh,source=fixture.addActor(state,{slots=4,type=3,actor=row.entry.actor})
            table.remove(state.worldExperiments.entries)
        end
        mesh.parent=root
        function mesh:GetWorld()return self.owner:GetWorld()end
        function mesh:GetNumChildrenComponents()return 0 end
        local setter=mesh.SetMaterial
        function mesh:SetMaterial(slot,material)
            if self.revoked then staleSetterAttempts=staleSetterAttempts+1 end
            assert(not self.revoked,'a stale root/component generation cannot receive any material setter')
            return setter(self,slot,material)
        end
        row.meshes[index]=mesh;row.sources[index]=source
    end
    row.body=row.meshes[1];row.source=row.sources[1]
    row.entry.mesh=row.body;row.entry.actor.Mesh=row.body;row.entry.actor.agent=true
end
for index=1,30 do
    local body,source,entry=fixture.addActor(state,{slots=4})
    entry.key=entry.actor:GetAddress();entry.name=entry.actor:GetFName();entry.mesh=body
    local row={body=body,source=source,entry=entry};bodies[index]=row
    replaceComponents(row,true)
    function entry.actor:K2_GetComponentsByClass()return row.meshes end
    function entry.actor:GetAttachedActors()return {}end
end
vision.WORK_STEPS=fixture.steps.steps;vision.ARRAY_QUERIES=fixture.steps.arrays
local function allHot()
    for _,row in ipairs(bodies)do
        for _,mesh in ipairs(row.meshes)do
            for slot in pairs(mesh.slots)do if mesh.slots[slot]~=state.vision.material then return false end end
        end
    end
    return true
end
local function checkQueues()
    local g=state.vision;local seen,records={},{};local scans,total=0,0
    for _,key in ipairs({'primaryWork','backgroundWork','cleanupWork'})do
        for _,head in ipairs(g[key]or {})do
            total=total+1
            if head.record then
                assert(not records[head.record],'an exact mesh has only one continuation')
                records[head.record]=head
                if head.record.retiring then
                    assert(head.kind=='restore'and key=='cleanupWork'and not head.parent,
                        'a retired mesh must retain only its cleanup transaction, without an obsolete scan parent')
                end
            end
            local job=head
            while job do
                assert(not seen[job],'a transaction must not retain duplicate queued chains');seen[job]=true
                if job.kind=='scan'then
                    scans=scans+1
                    assert(g.actors[job.actorId]==job.tracked and not job.tracked.retired,
                        'retiring an exact actor generation cancels all obsolete scan continuations immediately')
                    assert((job.priority and job.tracked.pending or job.tracked.backgroundPending)==job,
                        'body and attachment tokens retain their own exact current scan')
                end
                job=job.parent
            end
        end
    end
    assert(scans==g.pendingScans and scans<=60 and g.initialScans>=0 and g.initialScans<=scans)
    assert(total<=vision.MAX_WORK_SCANS+vision.MAX_MESHES,'standalone audits and cleanup retain finite record bounds')
    return total
end
local firstComplete,maxQueue,maxCleanupDelay,peak=0,0,0,0
local snapshots={}
for frame=1,6000 do
    if frame>=1800 and frame<=4200 and frame%80==0 then
        local row=bodies[(frame/80)%30+1]
        local old={meshes=row.meshes,root=row.root,tracked=state.vision.actors[row.entry.key],writes={}}
        for index,mesh in ipairs(old.meshes)do mesh.revoked=true;old.writes[index]=mesh.writes end
        retired[#retired+1]=old;replaceComponents(row,false)
    end
    if frame>=2100 and frame<=3900 then
        local index=math.floor(frame/120)%30+1
        bodies[index].entry.suspended=frame%120<45
    end
    local before=nativeTime;accounting=true;vision.update(state,frame/24.4);accounting=false
    peak=math.max(peak,nativeTime-before)
    local g=state.vision
    assert(staleSetterAttempts==0,'protected native failures cannot hide a setter attempt through a stale generation')
    assert(g.workSteps<=fixture.steps.steps and g.arrayQueries<=fixture.steps.arrays)
    maxQueue=math.max(maxQueue,checkQueues())
    if frame==1000 or frame==3000 then
        local hotSlots=0
        for _,row in ipairs(bodies)do
            for _,mesh in ipairs(row.meshes)do
                for _,material in pairs(mesh.slots)do if material==g.material then hotSlots=hotSlots+1 end end
            end
        end
        snapshots[#snapshots+1]=string.format('update%d actors=%d meshes=%d hotSlots=%d/960 pending=%d cleanup=%d',
            frame,g.actorCount,#g.meshOrder,hotSlots,g.pendingScans,#(g.cleanupWork or {}))
    end
    if firstComplete==0 and allHot()then firstComplete=frame end
    for _,old in ipairs(retired)do
        for index,mesh in ipairs(old.meshes)do assert(mesh.writes==old.writes[index])end
        if old.tracked and old.tracked.retired and not old.cleaned then
            old.retiredAt=old.retiredAt or frame
            local remains=false
            for _,record in ipairs(g.meshOrder)do if record.ownership.root==old.tracked.root then remains=true end end
            if not remains then
                old.cleaned=true;maxCleanupDelay=math.max(maxCleanupDelay,frame-old.retiredAt)
            else assert(frame-old.retiredAt<=100,'retired pins must release within100updates despite live audit saturation')end
        end
    end
    if frame==4500 then
        assert(g.actorCount==30 and #g.meshOrder==240 and allHot(),
            'after root churn stops all30current bodies must recover, with no retired records retained')
        for _,record in ipairs(g.meshOrder)do assert(not record.retiring)end
    end
end
assert(firstComplete>0 and firstComplete<1800 and maxCleanupDelay<=100)
assert(state.vision.actorCount==30 and #state.vision.meshOrder==240 and allHot())
assert(vision.WORK_SECONDS==.001 and nativeCost==.000004,'improvement must preserve the shipping deadline')
vision.restore(state)
for _,row in ipairs(bodies)do
    for index,mesh in ipairs(row.meshes)do
        for slot,source in pairs(row.sources[index])do assert(mesh.slots[slot]==source)end
    end
end
assert(#post.WeightedBlendables.Array==1,'exit must release every active, staged and retired material pin')
print('PASS queue progress: '..table.concat(snapshots,'; '))
print(string.format('PASS queue lifecycle:30NPCs/240rooted meshes,30root replacements, long scanner misses; first coverage=%dupdates, retired cleanup<=%dupdates, peakQueue=%d, peakAtomicMockMs=%.3f; current bodies and exact exit restore retained',
    firstComplete,maxCleanupDelay,maxQueue,peak*1000))

-- An actor can keep the exact same body while native LOD replaces its root.
-- That fresh attachment proof remains valid and must restore every original;
-- the unleased fast path must never turn a valid restoration into a drop.
do
    vision.WORK_STEPS=0
    local session,settings=fixture.session();assert(vision.apply(session,9,fixture.log))
    for frame=1,5 do vision.update(session,frame/24.4)end
    local mesh,source,entry=fixture.addActor(session,{slots=2})
    entry.mesh=mesh;entry.key=entry.actor:GetAddress();entry.name=entry.actor:GetFName()
    local function nativeRoot()
        local root=wrap(fixture.object({owner=entry.actor}))
        function root:GetOwner()return self.owner end
        function root:GetWorld()return self.owner:GetWorld()end
        function root:GetNumChildrenComponents()return 0 end
        return root
    end
    entry.actor.RootComponent=nativeRoot();mesh.parent=entry.actor.RootComponent
    function mesh:GetWorld()return self.owner:GetWorld()end
    function mesh:GetNumChildrenComponents()return 0 end
    function entry.actor:K2_GetComponentsByClass()return {mesh}end
    function entry.actor:GetAttachedActors()return {}end
    vision.WORK_STEPS=fixture.steps.steps
    local heatedAt
    for frame=1,300 do
        accounting=true;vision.update(session,frame/24.4);accounting=false
        if mesh.slots[0]==session.vision.material and mesh.slots[1]==session.vision.material
            and session.vision.initialScans==0 then heatedAt=frame;break end
    end
    assert(heatedAt,'a rooted body must complete before testing valid native reparenting')
    local lease=session.vision.meshes[mesh.id]
    local restored={};local setter=mesh.SetMaterial
    function mesh:SetMaterial(slot,material)
        if material==source[slot]then restored[slot]=true end
        return setter(self,slot,material)
    end
    entry.actor.RootComponent=nativeRoot();mesh.parent=entry.actor.RootComponent
    assert(session.vision.parts:current(lease.ownership,true),'the replacement native root must grant this unchanged body a valid restoration lease')
    local restoredAt
    for frame=1,300 do
        accounting=true;vision.update(session,(heatedAt+frame)/24.4);accounting=false
        if restored[0]and restored[1]and session.vision.meshes[mesh.id]~=lease then restoredAt=frame;break end
    end
    assert(restoredAt and next(lease.originals)==nil,
        'fresh current-root ownership must restore both original slots and complete the queued old-root record cleanup')
    vision.restore(session)
    for slot,material in pairs(source)do assert(mesh.slots[slot]==material)end
    assert(#settings.WeightedBlendables.Array==1)
    print(string.format('PASS valid native root replacement restores both originals during queued cleanup after%dupdates, then releases all pins',restoredAt))
end
