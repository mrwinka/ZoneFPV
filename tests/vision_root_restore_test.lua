-- Run real material transactions against the shared native API fixture.
-- This verifies assignments/restoration and does not claim rendered output.
ZONEFPV_VISION_FIXTURE_ONLY=true
local f=dofile('tests/vision_test.lua')
ZONEFPV_VISION_FIXTURE_ONLY=nil
local vision=f.vision
local parts=dofile('mod/Scripts/vision_parts.lua')
vision.WORK_STEPS=f.steps.steps;vision.ARRAY_QUERIES=f.steps.arrays

local function scene(owner,parent)
    local component=f.object({owner=owner,parent=parent})
    function component:GetOwner()return self.owner end
    function component:GetWorld()return self.owner:GetWorld()end
    function component:GetNumChildrenComponents()return 0 end
    return component
end
local function warm(state,meshes,start)
    for frame=1,500 do
        vision.update(state,(start or 0)+frame/35)
        local all=state.vision.material~=nil
        for _,mesh in ipairs(meshes)do
            for _,material in pairs(mesh.slots)do
                local identity=state.vision.surfaceIdentities and state.vision.surfaceIdentities[material.id]
                if not parts.matches(identity,material)then all=false end
            end
        end
        if all then return end
    end
    error('root restoration fixture did not complete thermal material assignment')
end
local function fixture(withWaist)
    local state,post=f.session()
    local body,source,entry=f.addActor(state,{slots=2})
    entry.key=entry.actor:GetAddress();entry.name=entry.actor:GetFName();entry.mesh=body
    local root=scene(entry.actor);entry.actor.RootComponent=root;body.parent=root
    function body:GetWorld()return self.owner:GetWorld()end
    local meshes={body};local waist,waistSource
    if withWaist then
        waist,waistSource=f.addActor(state,{slots=2,type=3,actor=entry.actor})
        table.remove(state.worldExperiments.entries);waist.parent=root
        function waist:GetWorld()return self.owner:GetWorld()end
        meshes[#meshes+1]=waist
    end
    function entry.actor:K2_GetComponentsByClass()return meshes end
    function entry.actor:GetAttachedActors()return {}end
    assert(vision.apply(state,9,f.log));warm(state,meshes)
    for _,mesh in ipairs(meshes)do
        local record=assert(state.vision.meshes[mesh.id])
        for slot,material in pairs(mesh.slots)do
            local colour=material.parameters[state.vision.materialSpec.color_parameter]
            assert(record.originals[slot]~=material and colour and colour.R>0,
                'fixture must start from an assigned, emitting identity-owned sensor material')
            assert(parts.matches(state.vision.surfaceIdentities[material.id],material))
        end
    end
    return {state=state,post=post,body=body,source=source,entry=entry,root=root,
        meshes=meshes,waist=waist,waistSource=waistSource}
end

do
    local row=fixture(true)
    local latest=f.object({BlendMode=0,parameters={GameOutfitRevision=2}})
    row.body.slots[0]=latest;warm(row.state,row.meshes,20)
    local lease=row.state.vision.meshes[row.body.id]
    assert(lease.originals[0]==latest,'appearance audit must capture the latest real source before root replacement')
    local replacement=scene(row.entry.actor);row.entry.actor.RootComponent=replacement
    for _,mesh in ipairs(row.meshes)do mesh.parent=replacement end
    local oldQueries=0;row.root.alive=false
    function row.root:GetOwner()oldQueries=oldQueries+1;error('departed root queried')end
    function row.root:GetWorld()oldQueries=oldQueries+1;error('departed root queried')end
    assert(not row.state.vision.parts:current(lease.ownership),
        'a replacement root never inherits ordinary material-write authority')
    local sensor=row.state.vision.material
    local report=vision.restore(row.state)
    assert(report.slotsRestored==4 and report.slotsUnleased==0 and oldQueries==0,
        'current NPC root recovery restores every old body/waist slot without querying the departed root')
    assert(row.body.slots[0]==latest and row.body.slots[1]==row.source[1],
        'root replacement must restore the latest captured outfit instead of leaving a quenched sensor material')
    for slot,original in pairs(row.waistSource)do assert(row.waist.slots[slot]==original)end
    assert(latest.parameters.GameOutfitRevision==2 and #row.post.WeightedBlendables.Array==1)
    vision.fixtureSensorDark(sensor)
end

local rejected=0
local function rejectCase(label,change)
    local row=fixture()
    local replacement=scene(row.entry.actor);row.entry.actor.RootComponent=replacement;row.body.parent=replacement
    local foreign=f.object({agent=true})
    function foreign:GetWorld()return f.world end
    function foreign:GetAttachParentActor()return row.entry.actor end
    change(row,replacement,foreign)
    local before=row.body.writes;local sensor=row.state.vision.material
    local report=vision.restore(row.state)
    assert(row.body.writes==before,label..' must perform zero target SetMaterial calls')
    assert(report.slotsUnleased==2,label..' must report revoked target restoration authority')
    assert(#row.post.WeightedBlendables.Array==1)
    vision.fixtureSensorDark(sensor);rejected=rejected+1
end
rejectCase('detached captured root',function(row)row.body.parent=row.root end)
rejectCase('foreign current root owner',function(_,replacement,foreign)replacement.owner=foreign end)
rejectCase('foreign intermediate NPC',function(row,replacement,foreign)row.body.parent=scene(foreign,replacement)end)
rejectCase('foreign intermediate equipment',function(row,replacement,foreign)
    local equipment=f.object();function equipment:GetWorld()return f.world end
    function equipment:GetAttachParentActor()return foreign end
    row.body.parent=scene(equipment,replacement)
end)
rejectCase('transferred original body',function(row,_,foreign)row.body.owner=foreign end)
rejectCase('recycled original body',function(row)row.body.fname='RecycledBodyAtSameAddress'end)
rejectCase('recycled original actor',function(row)row.entry.actor.fname='RecycledActorAtSameAddress'end)
rejectCase('recycled captured root',function(row)
    row.entry.actor.RootComponent=row.root;row.body.parent=row.root;row.root.fname='RecycledCapsuleAtSameAddress'
    function row.root:GetOwner()error('recycled root native getter queried')end
    function row.root:GetWorld()error('recycled root native getter queried')end
end)
rejectCase('different current root world',function(_,replacement)
    local other=f.object();function replacement:GetWorld()return other end
end)
rejectCase('leaf transfer from later parent getter',function(row,replacement,foreign)
    local intermediate=scene(row.entry.actor,replacement);row.body.parent=intermediate
    function intermediate:GetOwner()row.body.owner=foreign;return row.entry.actor end
end)
rejectCase('leaf recycle from later parent getter',function(row,replacement)
    local intermediate=scene(row.entry.actor,replacement);row.body.parent=intermediate
    function intermediate:GetOwner()row.body.fname='RecycledInsideParentOwner';return row.entry.actor end
end)
print(string.format('PASS real thermal root replacement restores latest body/waist sources, quenches private sensor, and rejects %d foreign/recycled/detached cases with zero target setters',rejected))
