local M=dofile('mod/Scripts/vision_parts.lua')
local serial=0
local null={IsValid=function()return false end,GetAddress=function()return 0 end,type=function()return 'UObject'end}
local function object(kind,world,owner)
    serial=serial+1
    local o={id=serial,name='Native_'..serial,kind=kind,world=world,owner=owner,alive=true}
    function o:IsValid()return self.alive end
    function o:GetAddress()return self.id end
    function o:GetFName()return self.name end
    function o:GetClass()return rawget(self,'class')or self end
    function o:GetWorld()return self.world or null end
    function o:GetOwner()return self.owner or null end
    function o:GetAttachParent()return self.parent or null end
    function o:GetAttachParentActor()return self.actorParent or null end
    function o:IsA(class)return class.kind=='AgentClass'and self.kind=='Agent'end
    return setmetatable(o,{__index=function()return null end})
end
local world=object('World');world.world=world
local pawn,camera=object('Player',world),object('Camera',world)
local actor=object('Agent',world)
local entry={actor=actor,key=actor.id,name=actor.name}
local agentClass=object('AgentClass')
local state=M.new(world,pawn,camera);state.agentClass=agentClass
local root=assert(state:root(entry))
local face=object('Face',world,actor)
local captured=assert(state:capture(root,face))
assert(state:current(captured)and state:current(captured,true),'genuine native null-parent wrapper is supported')
local ownerGetter=face.GetOwner
face.GetOwner=null;assert(not state:capture(root,face),'unavailable GetOwner sentinel cannot grant component authority')
face.GetOwner=ownerGetter;face.owner=null
assert(not state:capture(root,face),'reflected null owner is rejected rather than treated as optional')
face.owner=actor
local attachGetter=face.GetAttachParent
face.GetAttachParent=null
assert(not state:capture(root,face),'missing attachment getter cannot masquerade as a confirmed null parent')
face.GetAttachParent=attachGetter
local parentA,parentB=object('Scene',world,actor),object('Scene',world,actor)
face.parent=parentA;captured=assert(state:capture(root,face))
face.parent=parentB
assert(not state:current(captured)and state:current(captured,true),
    'same-NPC LOD reparent revokes rendering but permits proven baseline cleanup')
local other=object('Agent',world)
parentB.owner=other
assert(not state:current(captured,true),'a parent transferred to another NPC receives no restoration write')
parentB.owner=actor;face.parent=nil
local outfit=object('Equipment',world);outfit.actorParent=actor
local cloth=object('Mesh',world,outfit)
assert(state:capture(root,cloth),'exact native actor attachment proves separate equipment ownership')
state.agentClass=nil
assert(not state:capture(root,cloth),'unknown native Agent class must not admit arbitrary attached actors')
assert(state:capture(root,face),'unknown Agent class still permits components directly owned by the captured NPC')
state.agentClass=agentClass
other.actorParent=actor
local otherFace=object('Face',world,other)
assert(not state:capture(root,otherFace),'another attached Agent is never classified as equipment')
local borrowed=assert(state:capture(root,cloth))
outfit.actorParent=other
assert(not state:current(borrowed)and not state:current(borrowed,true),'intermediate actor transfer revokes writes and cleanup')
outfit.actorParent=actor
captured=assert(state:capture(root,face))
entry.actor=other;entry.key=other.id;entry.name=other.name
assert(not state:current(captured)and state:current(captured,true),
    'reused cache rows cannot grant rendering; captured original native ownership still permits cleanup')
entry.actor=actor;entry.key=actor.id;entry.name=actor.name
entry.key=entry.key+1;assert(not state:current(captured));entry.key=actor.id
entry.name='ReplacementName';assert(not state:current(captured));entry.name=actor.name
local originalName=face.name;face.name='RecycledSameAddress'
assert(not state:current(captured)and not state:current(captured,true),'same-address recycled component must never receive old snapshots')
face.name=originalName
local class=rawget(face,'class');face.class=object('OtherClass')
assert(not state:current(captured,true),'class replacement at a retained address invalidates identity');face.class=class
face.world=object('OtherWorld');assert(not state:current(captured,true));face.world=world
entry.suspended=true;assert(not state:current(captured)and state:current(captured,true));entry.suspended=nil
face.parent=parentA;parentA.parent=face
assert(not state:capture(root,face),'malformed attachment cycles stay bounded')
face.parent=nil;parentA.parent=nil
captured=assert(state:capture(root,face))
do
    -- A native UObject getter can return a fresh userdata alias for the same
    -- address. The final proof must still read actual FName/class/world, and
    -- mutations inside earlier getters may not reuse an earlier root proof.
    local function alias(target)
        return setmetatable({},{__index=function(_,key)
            local value=target[key]
            if type(value)=='function'then return function(_,...)return value(target,...)end end
            return value
        end})
    end
    local testWorld=object('World');testWorld.world=testWorld
    local npc=object('Agent',testWorld)
    local cache={actor=npc,key=npc.id,name=npc.name}
    local proof=M.new(testWorld,pawn,camera);local npcRoot=assert(proof:root(cache))
    local parent=object('Scene',testWorld,npc)
    local child=object('Face',testWorld,npc);child.parent=parent
    local lease=assert(proof:capture(npcRoot,child))
    local ownerGetter,worldGetter,parentGetter=child.GetOwner,child.GetWorld,child.GetAttachParent
    local parentOwner,parentWorld=parent.GetOwner,parent.GetWorld
    function child:GetOwner()return alias(npc)end
    function parent:GetOwner()return alias(npc)end
    function child:GetWorld()return alias(testWorld)end
    function parent:GetWorld()return alias(testWorld)end
    function child:GetAttachParent()return alias(parent)end
    local nameGetter,worldReader=npc.GetFName,npc.GetWorld
    local names,worlds=0,0
    function npc:GetFName()names=names+1;return nameGetter(self)end
    function npc:GetWorld()worlds=worlds+1;return worldReader(self)end
    assert(proof:current(lease)and names==3 and worlds==1,
        'native reads retain an initial actor identity guard and final proofs after getter mutations')
    child.GetWorld=worldGetter;parent.GetWorld=parentWorld;child.GetAttachParent=parentGetter
    local originalName,originalClass=npc.name,rawget(npc,'class')
    function child:GetOwner()npc.name='RootRecycledInsideGetOwner';return alias(npc)end
    assert(not proof:current(lease),'root FName mutation inside an owner getter revokes direct component authority')
    npc.name=originalName
    function child:GetOwner()npc.class=parent;return alias(npc)end
    assert(not proof:current(lease),'root class mutation inside an owner getter revokes direct component authority')
    npc.class=originalClass
    local foreignWorld=object('OtherWorld')
    function parent:GetOwner()npc.world=foreignWorld;return alias(npc)end
    child.GetOwner=ownerGetter
    assert(not proof:current(lease),'a later parent owner getter changing the root world is caught by the final proof')
    npc.world=testWorld;parent.GetOwner=parentOwner
    local childName,childClass=child.name,rawget(child,'class')
    function parent:GetOwner()child.name='ChildRecycledByParentGetter';return npc end
    assert(not proof:current(lease),'a later owner getter cannot recycle a component after its identity proof')
    child.name=childName
    function parent:GetOwner()child.class=parent;return npc end
    assert(not proof:current(lease),'a later owner getter cannot replace an earlier component class')
    child.class=childClass
    function parent:GetOwner()child.world=foreignWorld;return npc end
    assert(not proof:current(lease),'all component worlds are sampled after all owner getters')
    child.world=testWorld
    local otherParent=object('Scene',testWorld,npc)
    function parent:GetOwner()child.parent=otherParent;return npc end
    assert(not proof:current(lease),'all attachment parents are sampled after all owner getters')
    child.parent=parent;parent.GetOwner=parentOwner
    assert(proof:current(lease),'rejected getter mutations do not poison the next fresh validation')
    npc.name='ChangedBetweenValidations'
    assert(not proof:current(lease),'no root identity proof survives between validation calls')
end
do
    local seatWorld=object('World');seatWorld.world=seatWorld
    local npc=object('Agent',seatWorld)
    local npcComponent=object('Capsule',seatWorld,npc);npc.RootComponent=npcComponent
    local furniture=object('Furniture',seatWorld)
    local seat=object('Seat',seatWorld,furniture);npcComponent.parent=seat
    local cache={actor=npc,key=npc.id,name=npc.name}
    local proof=M.new(seatWorld,pawn,camera);proof.agentClass=agentClass
    local npcRoot=assert(proof:root(cache))
    local body=object('Body',seatWorld,npc);body.parent=npcComponent
    local lease=assert(proof:capture(npcRoot,body))
    assert(#lease.path==2 and proof:current(lease)and proof:current(lease,true),
        'a seated NPC body stops at its exact NPC-owned root before entering world furniture')
    function npcComponent:GetAttachParent()error('furniture above the NPC boundary must never be read')end
    assert(proof:current(lease)and proof:current(lease,true),
        'world attachments above the exact NPC root do not acquire material authority')
    local equipment=object('Equipment',seatWorld);equipment.actorParent=npc
    local gear=object('Gear',seatWorld,equipment);gear.parent=npcComponent
    local equipmentLease=assert(proof:capture(npcRoot,gear))
    assert(proof:current(equipmentLease)and proof:current(equipmentLease,true),
        'exact attached equipment may join the same seated NPC root boundary')
    local secondNPC=object('Agent',seatWorld);secondNPC.actorParent=npc
    gear.owner=secondNPC
    assert(not proof:current(equipmentLease)and not proof:current(equipmentLease,true),
        'a seated root boundary never admits an attached foreign Agent')
    gear.owner=equipment
    local intermediary=object('Scene',seatWorld,furniture);intermediary.parent=npcComponent
    body.parent=intermediary
    assert(not proof:capture(npcRoot,body)and not proof:current(lease)and not proof:current(lease,true),
        'a foreign intermediate scene is rejected before reaching the NPC boundary')
    body.parent=npcComponent
    local replacement=object('Capsule',seatWorld,npc);npc.RootComponent=replacement
    assert(not proof:rootCurrent(npcRoot)and not proof:current(lease)and not proof:current(lease,true),
        'replacing the native RootComponent binding revokes the captured boundary')
    npc.RootComponent=npcComponent
    local originalName=npcComponent.name;npcComponent.name='RecycledRootAtSameAddress'
    assert(not proof:current(lease)and not proof:current(lease,true),
        'same-address root recycling cannot retain the old seated body lease')
    npcComponent.name=originalName
    local originalClass=rawget(npcComponent,'class');npcComponent.class=object('OtherRootClass')
    assert(not proof:current(lease)and not proof:current(lease,true),
        'same-address root class replacement revokes the captured boundary')
    npcComponent.class=originalClass
    npcComponent.owner=furniture
    assert(not proof:root(cache)and not proof:current(lease)and not proof:current(lease,true),
        'the actor RootComponent property cannot authorize a root owned by furniture')
    npcComponent.owner=npc
    local otherWorld=object('OtherWorld');npcComponent.world=otherWorld
    assert(not proof:current(lease)and not proof:current(lease,true),
        'the exact NPC root must remain in the captured world')
    npcComponent.world=seatWorld
    local worldGetter=npcComponent.GetWorld
    function npcComponent:GetWorld()npc.RootComponent=replacement;return seatWorld end
    assert(not proof:current(lease)and not proof:current(lease,true),
        'root getter mutations must be checked against the final actor RootComponent binding')
    npcComponent.GetWorld=worldGetter;npc.RootComponent=npcComponent
    local actorWorldGetter=npc.GetWorld
    function npc:GetWorld()npc.RootComponent=replacement;return seatWorld end
    assert(not proof:current(lease)and not proof:current(lease,true),
        'an actor world getter cannot change the NPC root binding after an earlier binding read')
    npc.GetWorld=actorWorldGetter;npc.RootComponent=npcComponent
    assert(proof:current(lease)and proof:current(lease,true),
        'a fresh validation recovers only when every exact root binding is restored')
end
do
    local testWorld=object('World');testWorld.world=testWorld
    local npc=object('Agent',testWorld)
    local originalRoot=object('Capsule',testWorld,npc);npc.RootComponent=originalRoot
    local body=object('Body',testWorld,npc);body.parent=originalRoot
    local proof=M.new(testWorld,pawn,camera);proof.agentClass=agentClass
    local capturedRoot=assert(proof:root({actor=npc,key=npc.id,name=npc.name}))
    local lease=assert(proof:capture(capturedRoot,body))
    local replacement=object('Capsule',testWorld,npc);npc.RootComponent=replacement
    assert(not proof:current(lease,true),'a detached old root does not reach the current NPC boundary')
    body.parent=replacement
    assert(not proof:current(lease)and proof:current(lease,true),
        'same original mesh and owner may restore through a fresh NPC-owned current root')
    local oldReads=0
    originalRoot.alive=false
    function originalRoot:GetOwner()oldReads=oldReads+1;error('departed root owner queried')end
    function originalRoot:GetWorld()oldReads=oldReads+1;error('departed root world queried')end
    assert(proof:current(lease,true)and oldReads==0,
        'a departed old root at a different address is never dereferenced during recovery')
    local foreign=object('Agent',testWorld);foreign.actorParent=npc
    local intermediary=object('Scene',testWorld,foreign);intermediary.parent=replacement
    body.parent=intermediary
    assert(not proof:current(lease,true),'an intermediate attached foreign NPC cannot reach restoration authority')
    local equipment=object('Equipment',testWorld);equipment.actorParent=foreign
    intermediary.owner=equipment
    assert(not proof:current(lease,true),'equipment attached through a foreign NPC cannot authorize restoration')
    body.parent=replacement
    replacement.owner=foreign;assert(not proof:current(lease,true),'a foreign-owned current root is rejected')
    replacement.owner=npc
    replacement.world=object('OtherWorld');assert(not proof:current(lease,true),'a different-world current root is rejected')
    replacement.world=testWorld
    body.owner=foreign;assert(not proof:current(lease,true),'replacement recovery retains the original leaf owner')
    body.owner=npc
    local name=body.name;body.name='RecycledBody'
    assert(not proof:current(lease,true),'replacement recovery never adopts a recycled body identity')
    body.name=name
    originalRoot.alive=true;npc.RootComponent=originalRoot;body.parent=originalRoot
    originalRoot.name='RecycledRoot'
    assert(not proof:current(lease,true)and oldReads==0,
        'a recycled captured root at the same address is rejected before owner/world getter lookup')
    npc.RootComponent=replacement;body.parent=intermediary;intermediary.owner=npc
    local bodyName=body.name
    function intermediary:GetOwner()body.name='RecycledFromParentGetter';return npc end
    assert(not proof:current(lease,true),'a later parent owner getter cannot recycle an earlier restoration component')
    body.name=bodyName
    function intermediary:GetOwner()body.owner=foreign;return npc end
    assert(not proof:current(lease,true),'a later parent owner getter cannot transfer an earlier restoration component')
    body.owner=npc
    function intermediary:GetOwner()return npc end
    local ownerReads=0
    function intermediary:GetOwner()
        ownerReads=ownerReads+1
        if ownerReads==3 then npc.world=object('LateForeignWorld')end
        return npc
    end
    assert(not proof:current(lease,true),'final parent owner reads cannot move the NPC world after an earlier root proof')
    npc.world=testWorld;ownerReads=0
    function intermediary:GetOwner()
        ownerReads=ownerReads+1
        if ownerReads==3 then body.world=object('LateForeignWorld')end
        return npc
    end
    assert(not proof:current(lease,true),'final parent owner reads cannot move the leaf world after earlier world samples')
    body.world=testWorld
    function intermediary:GetOwner()return npc end
    local sibling=object('Scene',testWorld,npc);sibling.parent=replacement
    function intermediary:GetWorld()body.parent=sibling;return testWorld end
    assert(not proof:current(lease,true),'a later world getter cannot silently replace the fresh attachment path')
    intermediary.GetWorld=nil;body.parent=replacement
    assert(proof:current(lease,true),'rejected restoration proofs do not poison a corrected current NPC root')
end
do
    local reads={root=0,owner=0,world=0}
    local function watched(target)
        return setmetatable({},{__index=function(_,key)
            if key=='RootComponent'then reads.root=reads.root+1
            elseif key=='GetOwner'then reads.owner=reads.owner+1
            elseif key=='GetWorld'then reads.world=reads.world+1 end
            local value=target[key]
            if type(value)=='function'then return function(_,...)return value(target,...)end end
            return value
        end})
    end
    local testWorld=object('World');testWorld.world=testWorld
    local actorData=object('Agent',testWorld);local npc=watched(actorData)
    local componentData=object('Capsule',testWorld,npc);local component=watched(componentData)
    actorData.RootComponent=component
    local bodyData=object('Body',testWorld,npc);bodyData.parent=component
    local body=watched(bodyData)
    local cache={actor=npc,key=actorData.id,name=actorData.name}
    local proof=M.new(testWorld,pawn,camera)
    local root=assert(proof:root(cache));local lease=assert(proof:capture(root,body))
    local function rejectedBeforeGetters(actorInvalid)
        reads.root,reads.owner,reads.world=0,0,0
        assert(not proof:rootCurrent(root)and not proof:current(lease)
            and not proof:current(lease,true)and not proof:capture(root,body),
            'an invalid captured actor/root identity grants no capture, write or restoration authority')
        assert(reads.owner==0 and reads.world==0,
            'dead/recycled identities must be rejected before any GetOwner/GetWorld member lookup')
        assert(not actorInvalid or reads.root==0,
            'a dead/recycled actor must be rejected before any RootComponent property lookup')
    end
    actorData.alive=false;rejectedBeforeGetters(true);actorData.alive=true
    local actorName=actorData.name;actorData.name='RecycledActor';rejectedBeforeGetters(true);actorData.name=actorName
    local actorClass=rawget(actorData,'class');actorData.class=object('ReplacementActorClass')
    rejectedBeforeGetters(true);actorData.class=actorClass
    componentData.alive=false;rejectedBeforeGetters(false);componentData.alive=true
    local componentName=componentData.name;componentData.name='RecycledCapsule'
    rejectedBeforeGetters(false);componentData.name=componentName
    local componentClass=rawget(componentData,'class');componentData.class=object('ReplacementCapsuleClass')
    rejectedBeforeGetters(false);componentData.class=componentClass
    assert(proof:current(lease)and proof:current(lease,true),
        'fresh exact identities restore authority only after the rejected state is corrected')
end
local departedPlayerReads=0
for _,wrapper in ipairs({pawn,camera})do
    for key,value in pairs(wrapper)do
        if type(value)=='function'then wrapper[key]=function()departedPlayerReads=departedPlayerReads+1;error('old player/camera queried')end end
    end
end
assert(state:current(captured,true)and departedPlayerReads==0,
    'proven same-world NPC restoration uses scalar player/camera exclusions without querying unavailable old wrappers')
local nativeCalls=0
for _,wrapper in ipairs({world,pawn,camera,actor,face,parentA,parentB,outfit,other,agentClass})do
    for key,value in pairs(wrapper)do
        if type(value)=='function'then wrapper[key]=function()nativeCalls=nativeCalls+1;error('departed epoch UObject queried')end end
    end
end
state:abandon();state:abandon()
assert(not state:root(entry)and not state:rootCurrent(root)and not state:capture(root,face)
    and not state:current(captured)and not state:current(captured,true)and nativeCalls==0,
    'epoch abandonment is idempotent Lua-only retirement: no new or restoration authority can query old wrappers')
assert(state.retired and not state.world and not state.pawn and not state.camera and not state.agentClass)
print('PASS vision part authority: native missing/null sentinels, precise owner/world/Agent ancestry, entry reuse, identity/class recycling, LOD cleanup, transfers, bounded cycles and Lua-only epoch abandonment')
