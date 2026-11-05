-- Every reflected member lookup and native call consumes the same deadline.
-- The older fixture charges only IsValid/GetAddress and misses the repeated
-- owner/world/class/FName/attachment walks that dominated the live queue.
ZONEFPV_VISION_FIXTURE_ONLY=true
local fixture=dofile('tests/vision_test.lua')
ZONEFPV_VISION_FIXTURE_ONLY=nil
local vision=fixture.vision
local nativeTime,nativeDepth,accounting=0,0,false
local nativeCost=.000004
local counters={}
local wrapped=setmetatable({},{__mode='k'})
local function charge(key)
    if not accounting or nativeDepth>0 then return end
    nativeTime=nativeTime+nativeCost;counters[key]=(counters[key]or 0)+1
end
local function wrap(data)
    if wrapped[data]then return wrapped[data]end
    -- All four native validity/lifecycle methods have real cost. Missing
    -- reflected members below still pay their lookup cost before failing.
    if data.IsValid then
        data.HasAnyFlags=data.HasAnyFlags or function()return false end
        data.IsBeingDestroyed=data.IsBeingDestroyed or function()return false end
        data.IsActorBeingDestroyed=data.IsActorBeingDestroyed or function()return false end
    end
    local proxy={};wrapped[data]=proxy
    return setmetatable(proxy,{
        __index=function(_,key)
            charge('lookup:'..tostring(key))
            local value=data[key]
            if type(value)~='function'then return value end
            return function(...)
                charge(tostring(key));nativeDepth=nativeDepth+1
                local result=table.pack(pcall(value,...));nativeDepth=nativeDepth-1
                if not result[1]then error(result[2],0)end
                return table.unpack(result,2,result.n)
            end
        end,
        __newindex=function(_,key,value)data[key]=value end,
        __len=function()charge('array:length');return #data end,
    })
end
fixture.wrapNatives(wrap)
vision.clock=function()return nativeTime end
local function stateWithBodies(count,slots)
    vision.WORK_STEPS=0
    local state,post=fixture.session();assert(vision.apply(state,9,fixture.log))
    for frame=1,5 do vision.update(state,frame/24.4)end
    local bodies={}
    for _=1,count do
        local mesh,source,entry=fixture.addActor(state,{slots=slots})
        entry.mesh=mesh;entry.key=entry.actor:GetAddress();entry.name=entry.actor:GetFName()
        function mesh:GetWorld()return self.owner:GetWorld()end
        function mesh:GetNumChildrenComponents()return 0 end
        function entry.actor:K2_GetComponentsByClass()return {mesh}end
        function entry.actor:GetAttachedActors()return {}end
        bodies[#bodies+1]={mesh=mesh,source=source,entry=entry}
    end
    vision.WORK_STEPS=fixture.steps.steps;vision.ARRAY_QUERIES=fixture.steps.arrays
    return state,post,bodies
end
local function advance(state,frame)
    local before=nativeTime;accounting=true
    vision.update(state,frame/24.4)
    accounting=false
    local g=state.vision
    assert(g.workSteps<=fixture.steps.steps and g.arrayQueries<=fixture.steps.arrays)
    assert(g.pendingScans>=0 and g.initialScans>=0 and g.initialScans<=g.pendingScans)
    assert(#(g.primaryWork or {})+#(g.backgroundWork or {})<=vision.MAX_ACTORS)
    return nativeTime-before
end
local function hot(state,row)
    for slot in pairs(row.source)do if row.mesh.slots[slot]~=state.vision.material then return false end end
    return true
end
local function restore(state,post,rows)
    vision.restore(state)
    for _,row in ipairs(rows)do
        for slot,source in pairs(row.source)do assert(row.mesh.slots[slot]==source)end
    end
    assert(#post.WeightedBlendables.Array==1)
end

do
    local state,post,bodies=stateWithBodies(29,7)
    local completeAt,firstHot,totalSteps,peak=0,0,0,0
    for frame=1,320 do
        -- Brief scanner misses must not repeatedly restart an entire capture.
        if frame==35 then for i=1,3 do bodies[i].entry.suspended=true end
        elseif frame==42 then for i=1,3 do bodies[i].entry.suspended=false end end
        peak=math.max(peak,advance(state,frame));totalSteps=totalSteps+state.vision.workSteps
        local complete=true
        for _,row in ipairs(bodies)do
            if hot(state,row)then if firstHot==0 then firstHot=frame end else complete=false end
        end
        if complete then completeAt=frame;break end
    end
    assert(completeAt>0 and firstHot<200,
        'all reflected getters must share the deadline without delaying every body behind repeated native audits')
    for _,key in ipairs({'GetFName','GetClass','GetWorld','GetOwner','GetAttachParent','GetMaterial','GetNumMaterials','lookup:Parent'})do
        assert((counters[key]or 0)>0,'native deadline fixture must charge '..key)
    end
    assert(nativeCost==.000004 and vision.WORK_SECONDS==.001,
        'coverage improvement must not be manufactured by increasing the shipping time budget')
    restore(state,post,bodies)
    print(string.format('PASS all-accessor native deadline:29NPCs/203slots complete=%dupdates firstBody=%d observed24.4Hz=%.2fs avgPhases=%.2f peakMockMs=%.3f',
        completeAt,firstHot,completeAt/24.4,totalSteps/completeAt,peak*1000))
end

do
    local state,post,bodies=stateWithBodies(1,16)
    vision.WORK_STEPS=1
    local row=bodies[1];local getter=row.mesh.GetMaterial
    local foreign=fixture.addActor(state,{slots=1,type=3})
    local foreignOwner=foreign.owner;table.remove(state.worldExperiments.entries)
    local moved=false
    function row.mesh:GetMaterial(slot)
        if slot==3 and not moved then self.owner=foreignOwner;moved=true end
        return getter(self,slot)
    end
    for frame=1,160 do advance(state,frame)end
    assert(moved and row.mesh.writes==0,
        'a transfer inside a read-only baseline getter must never authorize a material setter')
    vision.restore(state)
    assert(row.mesh.writes==0 and #post.WeightedBlendables.Array==1,
        'foreign baseline pins must be discarded without a restoration setter')
    for slot,source in pairs(row.source)do assert(row.mesh.slots[slot]==source)end
    vision.WORK_STEPS=fixture.steps.steps
    print('PASS read-only baseline capture rechecks exact component identity; transfer inside getter cannot receive thermal or restoration setters')
end

do
    local state,post,bodies=stateWithBodies(1,1)
    vision.WORK_STEPS=1
    local row=bodies[1];local getter=row.mesh.GetMaterial
    local foreign=fixture.addActor(state,{slots=1,type=3})
    local foreignOwner=foreign.owner;table.remove(state.worldExperiments.entries)
    local reads,moved=0,false
    function row.mesh:GetMaterial(slot)
        reads=reads+1
        if reads==2 then self.owner=foreignOwner;moved=true end
        return getter(self,slot)
    end
    for frame=1,160 do advance(state,frame)end
    assert(moved and row.mesh.writes==0,
        'the full current attachment lease must be proved after deferred material reads and immediately before their setter')
    vision.restore(state)
    assert(row.mesh.writes==0 and row.mesh.slots[0]==row.source[0]and #post.WeightedBlendables.Array==1)
    vision.WORK_STEPS=fixture.steps.steps
    print('PASS deferred material read transfer is rejected by the fresh full lease immediately before the native setter')
end
