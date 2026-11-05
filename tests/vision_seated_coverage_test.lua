-- Native API simulation: furniture above an NPC root must not leave that
-- actor's otherwise eligible body/waist cold. This does not verify rendering.
ZONEFPV_VISION_FIXTURE_ONLY=true
local f=dofile('tests/vision_test.lua')
ZONEFPV_VISION_FIXTURE_ONLY=nil
local vision=f.vision
vision.WORK_STEPS=f.steps.steps;vision.ARRAY_QUERIES=f.steps.arrays

local function scene(owner,parent)
    local component=f.object({owner=owner,parent=parent})
    function component:GetOwner()return self.owner end
    function component:GetWorld()return self.owner:GetWorld()end
    function component:GetNumChildrenComponents()return 0 end
    return component
end
local state,post=f.session()
local furniture=f.object();function furniture:GetWorld()return f.world end
local seat=scene(furniture)
local seated,standing={},{}
for i=1,2 do
    local body,source,entry=f.addActor(state,{slots=3,x=i*100})
    entry.key=entry.actor:GetAddress();entry.name=entry.actor:GetFName();entry.mesh=body
    local root=scene(entry.actor,i==1 and seat or nil);entry.actor.RootComponent=root;body.parent=root
    local waist,waistSource=f.addActor(state,{slots=2,type=3,actor=entry.actor})
    table.remove(state.worldExperiments.entries);waist.parent=root
    function entry.actor:K2_GetComponentsByClass()return {body,waist}end
    function entry.actor:GetAttachedActors()return {}end
    local row={body=body,source=source,waist=waist,waistSource=waistSource,entry=entry,root=root}
    if i==1 then seated=row else standing=row end
end
assert(vision.apply(state,9,f.log))
local completed
for frame=1,500 do
    vision.update(state,frame/35)
    local g=state.vision
    assert(g.workSteps<=f.steps.steps and (g.arrayQueries or 0)<=f.steps.arrays)
    if seated.body.slots[0]==g.material and seated.waist.slots[0]==g.material
        and standing.body.slots[0]==g.material and standing.waist.slots[0]==g.material then
        completed=frame;break
    end
end
assert(completed,'both seated body/waist and standing neighbour must receive material assignments')
local held=assert(state.vision.meshes[seated.body.id])
assert(#held.ownership.path==2 and held.ownership.path[2].identity.object==seated.root,
    'the material lease must stop exactly at the NPC root and exclude the chair')
vision.restore(state)
for _,row in ipairs({seated,standing})do
    for slot,original in pairs(row.source)do assert(row.body.slots[slot]==original)end
    for slot,original in pairs(row.waistSource)do assert(row.waist.slots[slot]==original)end
end
assert(#post.WeightedBlendables.Array==1)

local changedState,changedPost=f.session()
local body,source,entry=f.addActor(changedState,{slots=16})
entry.key=entry.actor:GetAddress();entry.name=entry.actor:GetFName();entry.mesh=body
local root=scene(entry.actor,seat);entry.actor.RootComponent=root;body.parent=root
assert(vision.apply(changedState,9,f.log));vision.WORK_STEPS=1
local captured
for frame=1,300 do
    vision.update(changedState,frame/35)
    local record=changedState.vision.meshes[body.id]
    if record and record.capturing and next(record.capturing)then captured=true;break end
end
assert(captured and body.writes==0,'fixture must pause after baseline capture and before any material write')
entry.actor.RootComponent=scene(entry.actor,seat)
for frame=1,300 do vision.update(changedState,10+frame/35)end
assert(body.writes==0,'changing the NPC root binding cannot inherit a deferred material setter')
vision.restore(changedState)
for slot,original in pairs(source)do assert(body.slots[slot]==original)end
assert(#changedPost.WeightedBlendables.Array==1)
print('PASS seated NPC body/waist native assignments stop at the exact NPC root, restore originals, and reject deferred writes after root replacement')
