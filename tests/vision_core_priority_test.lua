-- Charge discovery as well as capture/write work. CharacterMesh0 deliberately
-- contains only a chevron, while visible modular geometry is a separate mesh.
ZONEFPV_VISION_FIXTURE_ONLY=true
local fixture=dofile('tests/vision_test.lua')
ZONEFPV_VISION_FIXTURE_ONLY=nil
local vision=fixture.vision
local nativeTime,nativeDepth,accounting=0,0,false
local nativeCost=.000004
local wrapped=setmetatable({},{__mode='k'})
local function charge()if accounting and nativeDepth==0 then nativeTime=nativeTime+nativeCost end end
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
fixture.wrapNatives(wrap);vision.clock=function()return nativeTime end
local function session()
    vision.WORK_STEPS=0
    local state,post=fixture.session();assert(vision.apply(state,9,fixture.log))
    for frame=1,5 do vision.update(state,frame/24.4)end
    vision.WORK_STEPS=fixture.steps.steps;vision.ARRAY_QUERIES=fixture.steps.arrays
    return state,post
end
local function root(actor)
    local component=wrap(fixture.object({owner=actor}))
    function component:GetOwner()return self.owner end
    function component:GetWorld()return self.owner:GetWorld()end
    function component:GetNumChildrenComponents()return 0 end
    return component
end
local function bodyPart(state,row,slots,patch)
    local mesh,source=fixture.addActor(state,{slots=slots,type=3,actor=row.entry.actor})
    table.remove(state.worldExperiments.entries);mesh.parent=row.root
    function mesh:GetWorld()return self.owner:GetWorld()end
    function mesh:GetNumChildrenComponents()return 0 end
    if patch then source[0].GetFullName=function()return '/Game/NPC/MI_uniform_chevron'end end
    row.parts[#row.parts+1]={mesh=mesh,source=source};row.components[#row.components+1]=mesh
    return mesh,source
end
local function actor(state,parts)
    local patch,patchSource,entry=fixture.addActor(state,{slots=1})
    patchSource[0].GetFullName=function()return '/Game/NPC/MI_uniform_chevron'end
    entry.mesh=patch;entry.key=entry.actor:GetAddress();entry.name=entry.actor:GetFName()
    local nativeRoot=root(entry.actor);entry.actor.RootComponent=nativeRoot;patch.parent=nativeRoot
    function patch:GetWorld()return self.owner:GetWorld()end
    function patch:GetNumChildrenComponents()return 0 end
    local row={entry=entry,root=nativeRoot,patch=patch,patchSource=patchSource,parts={},components={patch}}
    for _=1,parts do bodyPart(state,row,3)end
    entry.actor.agent=true
    function entry.actor:K2_GetComponentsByClass()return row.components end
    function entry.actor:GetAttachedActors()return {}end
    return row
end
local function hot(state,mesh)
    for _,material in pairs(mesh.slots)do
        local owned=false
        for _,sensor in pairs(state.vision.surfaceMaterials)do if material==sensor then owned=true;break end end
        if not owned then return false end
    end
    return true
end
local function advance(state,frame)
    accounting=true;vision.update(state,frame/24.4);accounting=false
    local g=state.vision
    assert(g.workSteps<=fixture.steps.steps and g.arrayQueries<=fixture.steps.arrays)
    assert((g.coreScans or 0)>=0 and (g.coreScans or 0)<=(g.initialScans or 0))
    assert(g.initialScans<=g.pendingScans and g.pendingScans<=vision.MAX_WORK_SCANS)
    for _,queue in ipairs({g.primaryWork,g.backgroundWork,g.cleanupWork})do
        for _,head in ipairs(queue)do
            local job=head
            while job do
                if job.coreProbes then assert(job.coreProbes<=vision.MAX_CORE_PROBES)end
                job=job.parent
            end
        end
    end
end
do
    local state,post=session();local rows={}
    for index=1,25 do rows[index]=actor(state,7)end
    local firstAt,everyAt,wholeAt,completeAt
    for frame=1,1600 do
        advance(state,frame)
        local any,whole,complete=0,0,true
        for _,row in ipairs(rows)do
            local core=row.parts[1].mesh;local seen=false
            for _,material in pairs(core.slots)do
                if material==state.vision.material then seen=true end
            end
            if seen then any=any+1 end
            if hot(state,core)then whole=whole+1 end
            for _,part in ipairs(row.parts)do if not hot(state,part.mesh)then complete=false end end
        end
        if any>0 then firstAt=firstAt or frame end
        if any==25 then everyAt=everyAt or frame end
        if whole==25 then wholeAt=wholeAt or frame end
        if whole<25 then
            for _,row in ipairs(rows)do assert(row.patch.writes==0,'patches must wait for one useful core on every initial NPC')end
        end
        if complete then completeAt=frame;break end
    end
    assert(firstAt and firstAt<=16 and everyAt and everyAt<=130 and wholeAt<=180,
        'bounded discovery cost must still heat substantive geometry faster than the previous patch-first queue')
    assert(completeAt and completeAt<=1600,'remaining modular pieces retain eventual coverage')
    vision.restore(state)
    for _,row in ipairs(rows)do
        assert(row.patch.slots[0]==row.patchSource[0])
        for _,part in ipairs(row.parts)do for slot,source in pairs(part.source)do assert(part.mesh.slots[slot]==source)end end
    end
    assert(#post.WeightedBlendables.Array==1)
    print(string.format('PASS core priority with all discovery charged:25NPCs/550slots first=%dupdates everyNPC=%d(%.2fs) wholeCore=%d allParts=%d; patches deferred, budgets and exact exit retained',
        firstAt,everyAt,everyAt/24.4,wholeAt,completeAt))
end
do
    local state,post=session();local row=actor(state,1)
    for frame=1,300 do advance(state,frame);if state.vision.initialScans==0 and hot(state,row.parts[1].mesh)then break end end
    local old=row.parts[1].mesh;local hint=assert(state.vision.actors[row.entry.key].core)
    assert(hint.mesh==old)
    local attempts=0;local setter=old.SetMaterial
    function old:SetMaterial(slot,material)attempts=attempts+1;return setter(self,slot,material)end
    old.fname='RecycledCoreAtSameAddress'
    local foreign=wrap(fixture.object({agent=true}));function foreign:GetWorld()return row.entry.actor:GetWorld()end
    old.owner=foreign
    local latest,latestSource=bodyPart(state,row,3)
    row.components[2]=latest;row.components[#row.components]=nil
    local replacedAt
    for frame=301,1200 do
        advance(state,frame)
        local current=state.vision.actors[row.entry.key].core
        if current and current.mesh==latest and hot(state,latest)then replacedAt=frame;break end
    end
    local current=state.vision.actors[row.entry.key].core
    assert(replacedAt and attempts==0,string.format('a recycled advisory hint must be replaced without any stale material setter: hot=%s attempts=%d hint=%s latest=%s old=%s patch=%s name=%s/%s failure=%s pending=%s',
        tostring(hot(state,latest)),attempts,tostring(current and current.mesh.id),tostring(latest.id),tostring(old.id),tostring(row.patch.id),tostring(current and current.identity.name),tostring(old:GetFName()),tostring(state.vision.parts.lastFailure),tostring(state.vision.actors[row.entry.key].pending and state.vision.actors[row.entry.key].pending.stage)))
    vision.restore(state)
    assert(attempts==0 and row.patch.slots[0]==row.patchSource[0])
    for slot,source in pairs(latestSource)do assert(latest.slots[slot]==source)end
    assert(#post.WeightedBlendables.Array==1)
    print('PASS exact native identity revokes recycled core advice; fresh direct replacement heats and restores with zero stale setters')
end
do
    local state,post=session();local row=actor(state,1);local healthy=actor(state,1)
    local mesh=row.parts[1].mesh;local getter=mesh.GetMaterial;local moved=false
    local foreign=wrap(fixture.object({agent=true}))
    function foreign:GetWorld()return row.entry.actor:GetWorld()end
    function mesh:GetMaterial(slot)
        if slot==0 and not moved then self.owner=foreign;moved=true end
        return getter(self,slot)
    end
    for frame=1,400 do advance(state,frame)end
    assert(moved and mesh.writes==0 and hot(state,healthy.parts[1].mesh),
        'transfer inside the advisory getter must never authorize a setter or hold other NPC cores behind its barrier')
    vision.restore(state)
    assert(mesh.writes==0 and #post.WeightedBlendables.Array==1)
    print('PASS advisory material getter transfer receives zero target setters and releases its core barrier without blocking healthy NPCs')
end
do
    local state,post=session();local row=actor(state,0)
    for _=1,12 do bodyPart(state,row,1,true)end
    local core=bodyPart(state,row,3)
    row.entry.actor.agent=true
    local observed,complete=false,false
    for frame=1,1200 do
        advance(state,frame)
        local tracked=state.vision.actors[row.entry.key]
        local job=tracked and tracked.pending
        if job and job.coreProbes==vision.MAX_CORE_PROBES then observed=true end
        if hot(state,core)then complete=true;break end
    end
    assert(observed and complete,'a capped advisory search must fall back and eventually cover a later body component')
    vision.restore(state);assert(#post.WeightedBlendables.Array==1)
    print('PASS staged core search caps at8probes per NPC and fallback retains eventual coverage beyond the probe window')
end
assert(vision.WORK_SECONDS==.001 and vision.WORK_STEPS==16 and vision.ARRAY_QUERIES==1)
