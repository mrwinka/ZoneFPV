local modulePath='mod/Scripts/player_double.lua'
local M=dofile(modulePath)
local classes,serial={},100
local sourceWrites,globalSearches=0,0
local function object(fields)
    serial=serial+1
    local o=fields or {};o.address=o.address or serial;o.name=o.name or 'Object_'..serial
    function o:IsValid()return not self.invalid and not self.destroyed end
    function o:HasAnyFlags()return self.dying or false end
    function o:GetAddress()return self.address end
    function o:GetFName()return self.name end
    function o:GetClass()return self.class or classes.Object end
    function o:GetWorld()return self.world end
    function o:GetOwner()return self.owner end
    function o:GetAttachParentActor()return self.parent end
    function o:IsActorBeingDestroyed()return self.dying or false end
    function o:IsAnyClass()return self.isClass or false end
    function o:IsA(c)
        return c==self.class or c==classes.MeshComponent and self.mesh
            or c==classes.Agent and self.npc or false
    end
    function o:GetFullName()return self.path or self.name end
    return o
end
local function trivial()
    local o=object({address=0,invalid=true})
    function o:type()return'TrivialObject'end
    return o
end
local function ufunction(owner,name,fn)
    local o=object({name=name,path='Function /Script/Engine.SkinnedMeshComponent:'..name})
    function o:type()return'UFunction'end
    return setmetatable(o,{__call=function(_,context,...)
        assert(context==owner,'reflected method requires its UObject calling context')
        return fn(context,...)
    end})
end
for _,name in ipairs({'Object','World','PC','Actor','MeshComponent','SkeletalMeshComponent','StaticMeshComponent','PoseableMeshComponent','Agent','Asset','Material','MaterialInstanceDynamic'})do
    classes[name]=object({name=name,isClass=true,path='/Script/'..(name=='Agent'and'Stalker2'or'Engine')..'.'..name})
end
StaticFindObject=function(path)
    local name=path:match('([^%.:]+)$');return classes[name]
end
FindAllOf=function()globalSearches=globalSearches+1;error('no world scan allowed')end
FindFirstOf=FindAllOf
FName=function(v)return v end
local function t(x,y,z)
    return {Translation={X=x or 0,Y=y or 0,Z=z or 0},Rotation={X=0,Y=0,Z=.5,W=math.sqrt(.75)},Scale3D={X=1,Y=1,Z=1}}
end
local function source(owner,class,name,flags)
    local c=object({owner=owner,class=class,name=name,world=owner.world,mesh=true,
        bVisible=true,bHiddenInGame=false,bRenderInMainPass=true,bOnlyOwnerSee=false,bOwnerNoSee=true,
        transform=t(1200,2300,85),asset=object({class=classes.Asset}),materials={object({class=classes.Material}),object({class=classes.Material})},
        bones={t(0,0,0),t(1,2,90)},reads=0})
    for k,v in pairs(flags or {})do c[k]=v end
    c.asset.boneCount=#c.bones
    if class==classes.StaticMeshComponent then c.StaticMesh=c.asset end
    function c:K2_GetComponentToWorld()self.reads=self.reads+1;return self.transform end
    function c:GetSkinnedAsset()return self.class==classes.SkeletalMeshComponent and self.asset or nil end
    function c:GetNumMaterials()return #self.materials end
    function c:GetMaterial(i)return self.materials[i+1]end
    function c:GetNumBones()return #self.bones end
    function c:GetBoneName(i)return 'Bone'..i end
    function c:GetParentBone(name)return name=='Bone0'and'None'or'Bone0'end
    function c:GetSocketTransform(name,space)assert(space==2);return self.bones[tonumber(name:sub(5))+1]end
    function c:SetVisibility()sourceWrites=sourceWrites+1;error('source visibility mutation')end
    function c:SetMaterial()sourceWrites=sourceWrites+1;error('source material mutation')end
    return c
end
local function fixture()
    local world=object({class=classes.World})
    local pawn=object({world=world,class=classes.PC,components={},attached={}})
    local pc=object({world=world,Pawn=pawn})
    local body=source(pawn,classes.SkeletalMeshComponent,'ShadowMesh',{bVisible=false,bHiddenInGame=true,bRenderInMainPass=false})
    local arms=source(pawn,classes.SkeletalMeshComponent,'Mesh',{bOnlyOwnerSee=true})
    pawn.Mesh=arms;pawn.ShadowMeshComponent=body;pawn.ShadowMesh=body
    pawn.components={arms,body}
    function pawn:K2_GetComponentsByClass(c)assert(c==classes.MeshComponent);return self.components end
    function pawn:GetAttachedActors(out,reset,recurse)
        assert(reset and recurse);for i,a in ipairs(self.attached)do out[i]=a end
    end
    local game={spawned={},time=0}
    function game:GetTimeSeconds(context)assert(context==pawn);return self.time end
    function game:BeginDeferredActorSpawnFromClass(context,class,transform,mode,owner,scale)
        assert(context==pawn and class==classes.Actor and mode==1 and owner==nil and scale==0)
        local a=object({class=classes.Actor,world=world,components={},tick=true})
        self.spawned[#self.spawned+1]=a
        function a:SetActorEnableCollision(v)assert(v==false);self.collision=v end
        function a:SetActorHiddenInGame(v)self.hidden=v end
        function a:SetActorTickEnabled(v)self.tick=v end
        function a:K2_DestroyActor()self.destroyCalls=(self.destroyCalls or 0)+1;self.destroyed=true end
        function a:AddComponentByClass(kind,manual,relative,deferred)
            assert((kind==classes.PoseableMeshComponent or kind==classes.StaticMeshComponent)and manual==false and deferred==true)
            local c=object({owner=self,world=world,class=kind,materials={},bones={},FirstPersonPrimitiveType=1,
                bEvaluateWorldPositionOffset=kind==classes.StaticMeshComponent and true or nil})
            self.components[#self.components+1]=c
            function c:SetMobility(v)assert(v==2)end
            function c:SetCollisionEnabled(v)assert(v==0);self.collision=v end
            function c:SetGenerateOverlapEvents(v)assert(v==false)end
            function c:SetVisibility(v,propagate)assert(propagate==false);self.visible=v end
            function c:SetHiddenInGame(v,propagate)assert(v==false and propagate==false)end
            function c:SetOwnerNoSee(v)assert(v==false)end
            function c:SetOnlyOwnerSee(v)assert(v==false)end
            -- Match UE4SS's actual member types: available UFunctions are
            -- callable userdata-like objects, missing methods are truthy
            -- non-callable TrivialObjects. The current game reports UE 5.5.
            c.SetSkeletalMesh=trivial();c.SetSkinnedAssetAndUpdate=trivial()
            local name=game.assignment=='legacy'and'SetSkeletalMesh'or'SetSkinnedAssetAndUpdate'
            if game.assignment~='missing'then
                c[name]=ufunction(c,name,function(target,asset,reinit)
                    assert(reinit==true);target.asset=asset;target.meshSetter=name
                    if name=='SetSkinnedAssetAndUpdate'then target.SkinnedAsset=asset
                    else target.SkeletalMesh=asset end
                end)
            end
            function c:GetSkinnedAsset()return self.SkinnedAsset end
            function c:GetNumBones()return self.asset and self.asset.boneCount or 0 end
            function c:SetStaticMesh(asset)self.asset=asset;return true end
            function c:SetMaterial(i,material)self.materials[i+1]=material;self.materialWrites=(self.materialWrites or 0)+1 end
            function c:GetMaterial(i)return self.materials[i+1]end
            c.SetFirstPersonPrimitiveType=ufunction(c,'SetFirstPersonPrimitiveType',function(target,value)
                assert(value==0);target.FirstPersonPrimitiveType=value
            end)
            c.SetEvaluateWorldPositionOffset=trivial()
            if kind==classes.StaticMeshComponent then
                c.SetEvaluateWorldPositionOffset=ufunction(c,'SetEvaluateWorldPositionOffset',function(target,value)
                    assert(value==false);target.bEvaluateWorldPositionOffset=value
                end)
            end
            c.CreateDynamicMaterialInstance=ufunction(c,'CreateDynamicMaterialInstance',function(target,index,parent,name)
                assert(name=='None')
                -- Actual UE 5.5 behavior: a dynamic source is returned as-is.
                if parent:IsA(classes.MaterialInstanceDynamic)then target:SetMaterial(index,parent);return parent end
                local mid=object({class=classes.MaterialInstanceDynamic,Parent=parent,parameters={},owner=target})
                mid.K2_CopyMaterialInstanceParameters=ufunction(mid,'K2_CopyMaterialInstanceParameters',function(copy,from,quick)
                    assert(quick==true);game.materialCopies=(game.materialCopies or 0)+1
                    local function params(value)
                        if value.Parent then params(value.Parent)end
                        for k,v in pairs(value.parameters or{})do copy.parameters[k]=v end
                    end
                    params(from)
                end)
                target:SetMaterial(index,mid);return mid
            end)
            function c:SetCastShadow(v)assert(v);self.shadow=v end
            function c:K2_SetWorldTransform(value,sweep,hit,teleport)assert(sweep==false and teleport);self.transform=value end
            function c:SetBoneTransformByName(name,value,space)assert(space==1);self.bones[name]=value end
            function c:GetBoneTransformByName(name,space)assert(space==1);return self.bones[name]end
            function c:SetComponentTickEnabled(v)self.tick=v end
            return c
        end
        function a:FinishAddComponent(c,manual)assert(c.owner==self and manual==false);c.registered=true end
        return a
    end
    function game:FinishSpawningActor(a)assert(a==self.spawned[#self.spawned]);a.finished=true;return a end
    return {world=world,pawn=pawn,pc=pc},game,body,arms
end
local function test(name,fn)
    sourceWrites,globalSearches=0,0
    fn();assert(sourceWrites==0 and globalSearches==0);print('PASS '..name)
end
test('actual body asset materials and pose are frozen at launch without spawning a PC',function()
    local s,game,body,arms=fixture()
    assert(M.start(s,game,10))
    local g=s.playerDouble;local a=g.actor;local c=a.components[1]
    assert(#game.spawned==1 and #a.components==1 and g.parts==1 and g.bones==2)
    assert(a.class==classes.Actor and a.owner==nil and a.parent==nil and a.collision==false and a.tick==false and a.hidden)
    assert(c.asset==body.asset and c.materials[1]==body.materials[1]and c.materials[2]==body.materials[2])
    assert(c.meshSetter=='SetSkinnedAssetAndUpdate'and c.SetSkeletalMesh:type()=='TrivialObject')
    assert(c.transform~=body.transform and c.transform.Translation.X==1200 and c.transform.Translation.Z==85)
    assert(c.bones.Bone1~=body.bones[2]and c.bones.Bone1.Translation.Z==90 and c.registered and c.tick)
    body.transform.Translation.X=999;body.bones[2].Translation.Z=999
    s.pawn.location={X=999999,Y=999999,Z=-5000}
    game.time=.001;M.update(s,10.3);assert(a.hidden and c.tick)
    game.time=.002;M.update(s,10.5);assert(not a.hidden and not c.tick and c.transform.Translation.X==1200 and c.bones.Bone1.Translation.Z==90)
    local reads=body.reads
    for i=1,100 do M.update(s,10.3+i)end
    assert(body.reads==reads and arms.reads==0,'flight updates never rescan or follow the moving hidden pawn')
    M.restore(s);assert(a.destroyCalls==1 and s.playerDouble==nil);M.restore(s);assert(a.destroyCalls==1)
end)
test('modular outfit and third-person attached equipment are copied once and NPCs are excluded',function()
    local s,game,body=fixture();local pawn=s.pawn
    local coat=source(pawn,classes.SkeletalMeshComponent,'Coat')
    local gear=object({world=s.world,class=classes.Actor,parent=pawn,components={}})
    local gun=source(gear,classes.SkeletalMeshComponent,'ThirdPersonWeapon')
    local strap=source(gear,classes.StaticMeshComponent,'Strap')
    gear.components={gun,strap}
    function gear:K2_GetComponentsByClass()return self.components end
    local npc=object({world=s.world,class=classes.Agent,parent=pawn,npc=true})
    function npc:K2_GetComponentsByClass()error('must not inspect an Agent')end
    local stale=source(npc,classes.SkeletalMeshComponent,'ForeignNPCMesh')
    pawn.components={body,coat,body,stale};pawn.attached={gear,npc}
    assert(M.start(s,game,0));local a=s.playerDouble.actor
    assert(#a.components==4 and s.playerDouble.parts==4)
    assert(a.components[2].asset==coat.asset and a.components[3].asset==gun.asset and a.components[4].asset==strap.asset)
    assert(stale.reads==0 and a.components[4].tick==false)
    assert(a.components[1].VisibilityBasedAnimTickOption==0 and a.components[2].VisibilityBasedAnimTickOption==0)
    for _,copy in ipairs(a.components)do assert(copy.FirstPersonPrimitiveType==0)end
    assert(a.components[4].bEvaluateWorldPositionOffset==false,'static gear cannot keep camera-dependent WPO after pose ticks stop')
    M.restore(s)
end)
test('shared live weapon material parameters are snapshotted once with no dynamic parent link',function()
    local s,game,body=fixture()
    local base=object({class=classes.Material,parameters={Dirt=.3,CameraOffset=4}})
    local inherited=object({class=classes.MaterialInstanceDynamic,Parent=base,parameters={Dirt=.8}})
    local live=object({class=classes.MaterialInstanceDynamic,Parent=inherited,parameters={CameraOffset=20}})
    local weapon=source(s.pawn,classes.StaticMeshComponent,'WeaponStaticPart',{materials={live}})
    body.materials={live};s.pawn.components={body,weapon}
    assert(M.start(s,game,0));local g=s.playerDouble;local a=g.actor
    local frozen=a.components[1].materials[1]
    assert(frozen~=live and frozen.Parent==base and frozen.parameters.CameraOffset==20 and frozen.parameters.Dirt==.8)
    assert(a.components[2].materials[1]==frozen and g.frozenMaterials==1 and game.materialCopies==1,
        'a material shared by body and weapon receives one independent owned snapshot')
    local writes=a.components[1].materialWrites+a.components[2].materialWrites
    live.parameters.CameraOffset=900;inherited.parameters.Dirt=0
    body.transform.Translation.X=9000;weapon.transform.Translation.X=8000
    game.time=.1;M.update(s,.3);game.time=.2;M.update(s,.5)
    assert(frozen.parameters.CameraOffset==20 and frozen.parameters.Dirt==.8 and frozen.Parent~=inherited,
        'FPV/source material changes cannot propagate through a retained dynamic parent')
    assert(a.components[2].transform.Translation.X==1200 and a.components[2].bEvaluateWorldPositionOffset==false
        and a.components[2].FirstPersonPrimitiveType==0 and not a.components[2].tick)
    local copies=game.materialCopies
    for i=1,50 do M.update(s,i)end
    assert(game.materialCopies==copies and a.components[1].materialWrites+a.components[2].materialWrites==writes,
        'flight updates do not copy/assign materials or track the live weapon')
    M.restore(s);assert(a.destroyCalls==1)
end)
test('optional material factory failure preserves the body and reports a bounded fallback',function()
    local s,game,body=fixture()
    local live=object({class=classes.MaterialInstanceDynamic,Parent=body.materials[1],parameters={CameraOffset=20}})
    body.materials={live};local begin=game.BeginDeferredActorSpawnFromClass
    function game:BeginDeferredActorSpawnFromClass(...)
        local a=begin(self,...);local add=a.AddComponentByClass
        function a:AddComponentByClass(...)
            local c=add(self,...);c.CreateDynamicMaterialInstance=trivial();return c
        end
        return a
    end
    local logs={};assert(M.start(s,game,0,function(line)logs[#logs+1]=line end));local a=game.spawned[1]
    assert(not a.destroyCalls and a.components[1].materials[1]==live and s.playerDouble.frozenMaterials==0)
    assert(table.concat(logs,'\n'):find('optional material snapshot unavailable',1,true)
        and table.concat(logs,'\n'):find('material factory unavailable',1,true))
    assert(live.parameters.CameraOffset==20 and s.playerDouble.status=='active');M.restore(s)
end)
test('missing optional render setters warn once while preserving a captured body and gear',function()
    local s,game,body=fixture();local strap=source(s.pawn,classes.StaticMeshComponent,'StaticWeaponPart')
    s.pawn.components={body,strap};local begin=game.BeginDeferredActorSpawnFromClass
    function game:BeginDeferredActorSpawnFromClass(...)
        local a=begin(self,...);local add=a.AddComponentByClass
        function a:AddComponentByClass(...)
            local c=add(self,...);c.SetFirstPersonPrimitiveType=trivial();c.SetEvaluateWorldPositionOffset=trivial();return c
        end
        return a
    end
    local logs={};assert(M.start(s,game,0,function(line)logs[#logs+1]=line end))
    local warnings=0;for _,line in ipairs(logs)do if line:find('optional ',1,true)then warnings=warnings+1 end end
    assert(warnings==2 and #s.playerDouble.actor.components==2 and s.playerDouble.staticWPODisabled==0)
    M.restore(s)
end)
test('a cyclic dynamic material parent graph fails without any source material writes',function()
    local s,game,body=fixture();local live=object({class=classes.MaterialInstanceDynamic})
    live.Parent=live;body.materials={live}
    local ok,why=M.start(s,game,0)
    assert(not ok and why:find('cyclic player material hierarchy',1,true)and game.spawned[1].destroyCalls==1)
    M.restore(s)
end)
test('real time spent in an immediately opened menu cannot freeze an unticked native pose',function()
    local s,game=fixture();assert(M.start(s,game,0));local a=s.playerDouble.actor;local c=a.components[1]
    for i=1,10 do M.update(s,i)end
    assert(a.hidden and c.tick and s.playerDouble.pendingFreeze,'no native world time passed while paused')
    game.time=.02;M.update(s,11);assert(a.hidden and c.tick)
    game.time=.1;M.update(s,12);assert(not a.hidden and not c.tick and not s.playerDouble.pendingFreeze)
    M.restore(s)
end)
test('failure of the native time accessor affects only the cosmetic body',function()
    local s,game=fixture();assert(M.start(s,game,0));local a=s.playerDouble.actor
    function game:GetTimeSeconds()error('world accessor unavailable')end
    local ok,why=M.update(s,1)
    assert(ok==false and why:find('world accessor unavailable',1,true)and a.destroyCalls==1)
    assert(s.playerDouble.status=='unavailable'and not s.pawn.destroyed)
    M.restore(s)
end)
test('a new flight removes the previous owned double and re-captures the current outfit',function()
    local s,game=fixture();assert(M.start(s,game,0));local old=s.playerDouble.actor
    local s2,game2,body2=fixture();assert(M.start(s2,game2,1));assert(old.destroyCalls==1)
    assert(s2.playerDouble.actor.components[1].asset==body2.asset)
    M.restore(s);assert(old.destroyCalls==1);M.restore(s2)
end)
test('a valid but empty native shadow falls back to the actual blueprint shadow body',function()
    local s,game,body,arms=fixture()
    local empty=source(s.pawn,classes.SkeletalMeshComponent,'EmptyNativeShadow')
    empty.asset=nil;s.pawn.ShadowMeshComponent=empty;s.pawn.components={empty,arms,body}
    assert(M.start(s,game,0))
    assert(#s.playerDouble.actor.components==1 and s.playerDouble.actor.components[1].asset==body.asset)
    assert(arms.reads==0 and empty.reads==0)
    M.restore(s)
end)
test('UE 5.1 skeletal asset properties work without newer skinned-asset UFunctions',function()
    local s,game,body=fixture()
    game.assignment='legacy'
    body.GetSkinnedAsset=false;body.GetSkeletalMeshAsset=false;body.SkeletalMesh=body.asset
    assert(M.start(s,game,0))
    assert(s.playerDouble.actor.components[1].asset==body.SkeletalMesh)
    assert(s.playerDouble.actor.components[1].meshSetter=='SetSkeletalMesh')
    M.restore(s)
end)
test('missing setters represented by truthy TrivialObjects fail without calling them',function()
    local s,game=fixture();game.assignment='missing'
    local ok,why=M.start(s,game,0);local a=game.spawned[1]
    assert(not ok and why:find('no reflected UFunction',1,true)and not why:find('attempt to call',1,true))
    assert(a.destroyCalls==1 and a.hidden);M.restore(s)
end)
test('a reflected setter that silently leaves no assigned native asset fails readback',function()
    local s,game=fixture();local begin=game.BeginDeferredActorSpawnFromClass
    function game:BeginDeferredActorSpawnFromClass(...)
        local a=begin(self,...);local add=a.AddComponentByClass
        function a:AddComponentByClass(...)
            local c=add(self,...)
            c.SetSkinnedAssetAndUpdate=ufunction(c,'SetSkinnedAssetAndUpdate',function()end)
            return c
        end
        return a
    end
    local ok,why=M.start(s,game,0);local a=game.spawned[1]
    assert(not ok and why:find('asset assignment failed',1,true)and a.destroyCalls==1 and a.hidden)
    M.restore(s)
end)
test('an assigned native asset with a different skeleton count fails before pose writes',function()
    local s,game=fixture();local begin=game.BeginDeferredActorSpawnFromClass
    function game:BeginDeferredActorSpawnFromClass(...)
        local a=begin(self,...);local add=a.AddComponentByClass
        function a:AddComponentByClass(...)
            local c=add(self,...)
            function c:GetNumBones()return 0 end
            return c
        end
        return a
    end
    local ok,why=M.start(s,game,0);local a=game.spawned[1]
    assert(not ok and why:find('bone count mismatch',1,true)and a.destroyCalls==1 and a.hidden)
    M.restore(s)
end)
test('missing full third-person source and missing cooked class fail without NPC fallbacks or retries',function()
    local s,game=fixture();s.pawn.ShadowMesh=nil;s.pawn.ShadowMeshComponent=nil;s.pawn.components={s.pawn.Mesh}
    local ok,why=M.start(s,game,0);assert(not ok and why:find('third%-person body unavailable')and #game.spawned==0)
    s.pawn.ShadowMeshComponent=source(s.pawn,classes.SkeletalMeshComponent,'NewShadow')
    assert(not M.start(s,game,1)and #game.spawned==0,'same failed session does not retry resource creation')
    M.restore(s)
    local fresh=dofile(modulePath);s,game=fixture()
    local saved=classes.PoseableMeshComponent;classes.PoseableMeshComponent=nil
    ok,why=fresh.start(s,game,0);assert(not ok and why:find('PoseableMeshComponent',1,true)and #game.spawned==0)
    classes.PoseableMeshComponent=saved;fresh.restore(s)
end)
test('an unflagged first-person arms mesh cannot replace a missing full body',function()
    local s,game,body,arms=fixture()
    body.asset=nil;arms.bOnlyOwnerSee=false
    local ok,why=M.start(s,game,0)
    assert(not ok and why:find('third%-person body unavailable')and #game.spawned==0)
    M.restore(s)
end)
test('partial copy errors destroy the whole carrier and do not expose an incomplete model',function()
    local s,game=fixture();local begin=game.BeginDeferredActorSpawnFromClass
    function game:BeginDeferredActorSpawnFromClass(...)
        local a=begin(self,...);local add=a.AddComponentByClass
        function a:AddComponentByClass(...)
            local c=add(self,...)
            function c:SetBoneTransformByName()error('cooked pose setter unavailable')end
            return c
        end
        return a
    end
    local ok,why=M.start(s,game,0);local a=game.spawned[1]
    assert(not ok and why:find('cooked pose setter unavailable',1,true)and a.destroyCalls==1 and a.hidden)
    assert(s.playerDouble.status=='unavailable');M.restore(s);assert(a.destroyCalls==1)
end)
test('a native setter that silently retains a wrong pose fails verification before reveal',function()
    local s,game=fixture();local begin=game.BeginDeferredActorSpawnFromClass
    function game:BeginDeferredActorSpawnFromClass(...)
        local a=begin(self,...);local add=a.AddComponentByClass
        function a:AddComponentByClass(...)
            local c=add(self,...)
            function c:GetBoneTransformByName()return t(0,0,500)end
            return c
        end
        return a
    end
    local ok,why=M.start(s,game,0);local a=game.spawned[1]
    assert(not ok and why:find('pose verification failed',1,true)and a.destroyCalls==1 and a.hidden)
    M.restore(s)
end)
test('pawn replacement world changes and dying actors retire their own double',function()
    for _,change in ipairs({
        function(s)s.pc.Pawn=object({world=s.world,class=classes.PC})end,
        function(s)s.pawn.world=object({class=classes.World})end,
        function(s)s.pawn.name='RecycledPC';s.pawn.class=classes.Agent end,
        function(s)s.pawn.dying=true end,
    })do
        local s,game=fixture();assert(M.start(s,game,0));local a=s.playerDouble.actor
        change(s);M.update(s,.3);assert(a.destroyCalls==1 and s.playerDouble.status=='retired')
        M.restore(s);assert(a.destroyCalls==1)
    end
end)
test('reused transferred or attached carriers cannot receive cleanup writes',function()
    for _,change in ipairs({
        function(a)a.name='PooledOtherActor'end,
        function(a)a.class=classes.Agent end,
        function(a)a.world=object({class=classes.World})end,
        function(a)a.owner=object({class=classes.PC})end,
        function(a)a.parent=object({class=classes.PC})end,
        function(a)function a:GetOwner()error('native owner unavailable')end end,
        function(a)function a:GetAttachParentActor()error('native parent unavailable')end end,
    })do
        local s,game=fixture();assert(M.start(s,game,0));local a=s.playerDouble.actor
        a.hidden=false;change(a);M.update(s,.3);M.restore(s);assert(a.destroyCalls==nil and not a.hidden)
    end
end)
test('source ownership changes during snapshot abort before allocating a carrier',function()
    local s,game,body=fixture();local old=body.GetSocketTransform
    function body:GetSocketTransform(...)
        self.owner=object({world=s.world,class=classes.Agent,npc=true})
        return old(self,...)
    end
    local ok,why=M.start(s,game,0);assert(not ok and why:find('changed during snapshot',1,true)and #game.spawned==0)
    M.restore(s)
end)
test('invalid bone count and malformed transforms cannot allocate a model',function()
    for _,change in ipairs({
        function(body)function body:GetNumBones()return 513 end end,
        function(body)body.transform.Translation.X=0/0 end,
        function(body)function body:GetNumMaterials()return 33 end end,
    })do
        local s,game,body=fixture();change(body);assert(not M.start(s,game,0));assert(#game.spawned==0);M.restore(s)
    end
end)
test('epoch abandonment forgets an active carrier without any native query or later cleanup',function()
    local s,game=fixture();assert(M.start(s,game,0));local g=s.playerDouble;local a=g.actor
    local nativeCalls=0
    for _,wrapper in ipairs({a,a.components[1],s.pawn,s.pc,s.world})do
        for key,value in pairs(wrapper)do
            if type(value)=='function'then wrapper[key]=function()nativeCalls=nativeCalls+1;error('old epoch queried')end end
        end
    end
    M.abandon(s);M.abandon(s);M.restore(s)
    assert(nativeCalls==0 and not s.playerDouble and not g.actor and g.status=='abandoned'and not a.destroyCalls)
    local fresh,nextGame=fixture();assert(M.start(fresh,nextGame,1))
    assert(nativeCalls==0,'starting another flight cannot destroy the abandoned private active carrier')
    local nextActor=fresh.playerDouble.actor;M.abandon(nil);M.restore(fresh)
    assert(not nextActor.destroyCalls,'global abandonment also revokes the session carrier without native cleanup')
end)
test('resident native classes with colon paths need no asset loader',function()
 local originalM,find,load=M,StaticFindObject,LoadAsset
 local probes,loads=0,0
 M=dofile(modulePath)
 StaticFindObject=function(path)
  if path:match('^/Script/Engine%.')then return nil end
  if path:match('^/Script/Engine:')then probes=probes+1;return find(path)end
  return find(path)
 end
 LoadAsset=function()loads=loads+1;return nil end
 local s,game=fixture();assert(M.start(s,game,0),'resident colon native classes must prepare the same complete cosmetic body')
 assert(probes>0 and loads==0,'resident native classes must avoid failed AssetRegistry/soft asset loading')
 M.restore(s);M=originalM;StaticFindObject=find;LoadAsset=load
end)
test('cached native class metadata is rechecked before another carrier',function()
 for _,field in ipairs({'isClass','path'})do
  local s,game=fixture();assert(M.start(s,game,0));M.restore(s)
  local saved=classes.Actor[field];if field=='isClass'then classes.Actor[field]=false else classes.Actor[field]='/Script/Engine.OtherActor'end
  local again,nextGame=fixture();assert(not M.start(again,nextGame,0)and #nextGame.spawned==0,'stale cached native class cannot authorize another carrier')
  M.restore(again);classes.Actor[field]=saved
 end
end)
test('a colon lookup with a different class path is rejected before spawn',function()
 local originalM,find,load=M,StaticFindObject,LoadAsset
 M=dofile(modulePath)
 StaticFindObject=function(path)
  if path=='/Script/Engine.Actor'then return nil end
  if path=='/Script/Engine:Actor'then return classes.PoseableMeshComponent end
  return find(path)
 end
 LoadAsset=function()return nil end
 local s,game=fixture();assert(not M.start(s,game,0)and #game.spawned==0,'wrong exact native class cannot authorize carrier allocation')
 M.restore(s);M=originalM;StaticFindObject=find;LoadAsset=load
end)
test('shipping Object-colon native ancestors avoid registry misses while a genuine Poseable miss keeps its loader',function()
 local originalM,find,load=M,StaticFindObject,LoadAsset
 local saved={};for name,c in pairs(classes)do saved[name]={path=c.path,super=c.super,method=c.GetSuperStruct}end
 for name,c in pairs(classes)do
  c.path='Object /Script/'..((name=='Agent'or name=='PC')and'Stalker2'or'Engine')..':'..name
  function c:GetSuperStruct()return self.super end
 end
 classes.PC.path='Object /Script/Stalker2:PC';classes.PC.super=classes.Actor
 classes.SkeletalMeshComponent.super=classes.MeshComponent;classes.StaticMeshComponent.super=classes.MeshComponent
 local loads={};StaticFindObject=function(path)
  if path:match('^/Script/Engine[%.:]')then return nil end
  return find(path)
 end
 LoadAsset=function(path)
  local name=path:match('([^%.:]+)$');loads[#loads+1]=name
  assert(name=='PoseableMeshComponent','resident native ancestors must precede registry loading: '..tostring(name))
  return classes[name]
 end
 M=dofile(modulePath);local s,game,body=fixture()
 local gear=source(s.pawn,classes.StaticMeshComponent,'OwnedStaticGear');s.pawn.components[#s.pawn.components+1]=gear
 body.materials[1]=object({class=classes.MaterialInstanceDynamic,Parent=body.materials[1],parameters={Heat=1}})
 local logs={};assert(M.start(s,game,0,function(line)logs[#logs+1]=line end),'fresh native ancestor metadata must resolve the same complete body')
 assert(#loads==1 and loads[1]=='PoseableMeshComponent','only the genuinely absent constructor class keeps asset loading')
 local routes=s.playerDouble.classResolutions
 assert(routes.Actor=='ancestor'and routes.SkeletalMeshComponent=='ancestor'and routes.MeshComponent=='ancestor'
  and routes.StaticMeshComponent=='ancestor'and routes.MaterialInstanceDynamic=='ancestor'and routes.PoseableMeshComponent=='loader')
 assert(#s.playerDouble.actor.components==2 and s.playerDouble.frozenMaterials==1)
 assert(logs[1]:find('Player double native classes:',1,true)and logs[1]:find('PoseableMeshComponent=loader',1,true))
 print('TRACE shipping native class miss: five exact resident classes via owned ancestors; only Poseable loader=1; complete body+gear and isolated MID retained')
 M.restore(s);M=originalM;StaticFindObject=find;LoadAsset=load
 for name,row in pairs(saved)do classes[name].path=row.path;classes[name].super=row.super;classes[name].GetSuperStruct=row.method end
end)
local function scopedNativeFixture(run)
 local originalM,find,load=M,StaticFindObject,LoadAsset
 local saved={};for name,c in pairs(classes)do saved[name]={path=c.path,class=c.class,outer=c.GetOuter,name=c.name}end
 local meta=object({isClass=true,path='Object /Script/CoreUObject:Class'});meta.class=meta
 local packageClass=object({isClass=true,path='Object /Script/CoreUObject:Package',class=meta})
 local package=object({path='Object /Script/Engine',class=packageClass})
 for name,c in pairs(classes)do
  c.path='Object /Script/'..((name=='Agent'or name=='PC')and'Stalker2'or'Engine')..':'..name;c.class=meta
  function c:GetOuter()return package end
 end
 local s,game,body,arms=fixture()
 local opaque=object({isClass=true,path='Object /Game/Player:OpaqueDerived',class=meta})
 function body:GetClass()return opaque end;function arms:GetClass()return opaque end
 local gear=source(s.pawn,classes.StaticMeshComponent,'OwnedStaticGear')
 function gear:GetClass()return opaque end;s.pawn.components[#s.pawn.components+1]=gear
 local counts={loads=0,scoped=0,misses=0};local targets={MeshComponent=true,SkeletalMeshComponent=true,StaticMeshComponent=true}
 StaticFindObject=function(first,outer,name,exact)
  if type(first)=='table'then
   counts.scoped=counts.scoped+1
   assert(first==meta and outer==package and targets[name]and exact==true,'native lookup must use actual exact metadata scope')
   if counts.onScoped then return counts.onScoped(name,classes[name],meta,package,packageClass,s)end
   return classes[name]
  end
  local short=first:match('([^%.:]+)$')
  if targets[short]then counts.misses=counts.misses+1;return nil end
  return find(first)
 end
 LoadAsset=function(path)
  local name=path:match('([^%.:]+)$');if targets[name]then counts.loads=counts.loads+1 end
  return classes[name]
 end
 M=dofile(modulePath)
 local ok,why=pcall(run,s,game,counts,meta,package,packageClass)
 M.restore(s);M=originalM;StaticFindObject=find;LoadAsset=load
 for name,row in pairs(saved)do local c=classes[name];c.path=row.path;c.class=row.class;c.GetOuter=row.outer;c.name=row.name end
 assert(ok,why)
end
test('three resident component classes use exact package scope before global misses',function()
 scopedNativeFixture(function(s,game,counts)
  assert(M.start(s,game,0),'scoped native metadata must prepare the complete cosmetic body')
  assert(counts.loads==0,'three resident component classes must not fall through to asset loading; observed='..counts.loads)
  assert(counts.scoped==3 and counts.misses==0,'exact scoped metadata must avoid all six known global misses')
  local routes=s.playerDouble.classResolutions
  assert(routes.Actor=='resident'and routes.SkeletalMeshComponent=='scoped'and routes.MeshComponent=='scoped'and routes.StaticMeshComponent=='scoped')
  assert(#s.playerDouble.actor.components==2 and s.playerDouble.bones==2)
  print('TRACE exact scoped component lookup: global misses=0; scoped=3; relevant asset loads=0; complete body+gear retained')
 end)
end)
test('scoped native lookup rejects unproven metadata and preserves bounded loader compatibility',function()
 for _,fault in ipairs({'package_path','package_class','metaclass','result_path','result_notclass','result_outer','result_metaclass','changed_anchor','changed_meta_name'})do
  scopedNativeFixture(function(s,game,counts,meta,package,packageClass)
   if fault=='package_path'then package.path='Object /Script/OtherPlugin'
   elseif fault=='package_class'then packageClass.path='Object /Script/CoreUObject:OtherPackage'
   elseif fault=='metaclass'then meta.path='Object /Script/CoreUObject:OtherClass'
   else counts.onScoped=function(name,result)
    if fault=='changed_anchor'then classes.Actor.GetOuter=function()return object({class=packageClass,path='Object /Script/Engine'})end;return result end
    if fault=='changed_meta_name'then meta.name=meta.name..'_reused';return result end
    local replacement=object({isClass=fault~='result_notclass',path=fault=='result_path'and'Object /Script/Foreign:'..name or result.path,
      class=fault=='result_metaclass'and classes.Object or meta})
    function replacement:GetOuter()return fault=='result_outer'and s.world or package end
    return replacement
   end end
   assert(M.start(s,game,0),'unproven scoped hint keeps the existing exact loader path: '..fault)
   assert(counts.loads>0 and s.playerDouble.classResolutions.SkeletalMeshComponent=='loader','unproven metadata must not populate the cache: '..fault)
   assert(counts.scoped<=3,'rejected scopes keep a fixed bounded lookup count')
  end)
 end
end)
test('scoped lookup callback source drift cannot allocate a cosmetic carrier',function()
 scopedNativeFixture(function(s,game,counts)
  counts.onScoped=function(name,result) s.pawn.world=object({class=classes.World});return result end
  local ok=M.start(s,game,0)
  assert(not ok and #game.spawned==0,'a fresh source guard must close after metadata lookup before allocation')
 end)
end)
test('native ancestor hints keep a sixteen-class bound and reject cycles or foreign Actor paths',function()
 for _,fault in ipairs({'deep','cycle','foreign','not_class'})do
  local originalM,find,load=M,StaticFindObject,LoadAsset
  M=dofile(modulePath);local s,game=fixture();local superReads=0
  local seed
  if fault=='deep'then
   seed=classes.Actor
   for index=1,17 do
    local derived=object({isClass=true,path='Class /Game/Player.Derived'..index,super=seed})
    function derived:GetSuperStruct()superReads=superReads+1;return self.super end
    seed=derived
   end
  else
   seed=object({isClass=fault~='not_class',path=fault=='foreign'and'Class /Script/OtherPlugin.Actor'or'Class /Game/Player.CustomPawn'})
   function seed:GetSuperStruct()superReads=superReads+1;return fault=='cycle'and self or nil end
  end
  s.pawn.class=seed
  StaticFindObject=function(path)if path:match('^/Script/Engine[%.:]Actor$')then return nil end;return find(path)end
  LoadAsset=function()return nil end
  local ok=M.start(s,game,0)
  assert(not ok and #game.spawned==0 and superReads<=16,'unproven exact Actor cannot authorize a carrier: '..fault)
  M.restore(s);M=originalM;StaticFindObject=find;LoadAsset=load
 end
end)
test('unflagged PDA mesh attached to first-person arms is not frozen into body',function()
 local s,game,body,arms=fixture()
 body.AttachParent=arms -- full-body root still owns its third-person outfit
 local pda=source(s.pawn,classes.StaticMeshComponent,'AnimatedHandheldPDA',{AttachParent=arms})
 local shell=source(s.pawn,classes.StaticMeshComponent,'PDAOuterShell',{AttachParent=pda})
 local outfit=source(s.pawn,classes.StaticMeshComponent,'ThirdPersonOutfit',{AttachParent=body})
 s.pawn.components={arms,body,pda,shell,outfit}
 assert(M.start(s,game,0))
 local copied={};for _,c in ipairs(s.playerDouble.actor.components)do copied[c.asset]=true end
 assert(copied[body.asset]and copied[outfit.asset],'body/outfit must remain complete')
 assert(not copied[pda.asset]and not copied[shell.asset],'first-person PDA branch must not survive as a cosmetic snapshot')
 M.restore(s)
end)
test('separate owned handheld actor rooted on arms is also viewmodel-only',function()
 local s,game,body,arms=fixture()
 local item=object({class=classes.Actor,world=s.world,owner=s.pawn,parent=s.pawn})
 local root=source(item,classes.StaticMeshComponent,'HeldItemRoot',{AttachParent=arms})
 local screen=source(item,classes.StaticMeshComponent,'HeldItemScreen',{AttachParent=root})
 function item:K2_GetComponentsByClass(c)assert(c==classes.MeshComponent);return{root,screen}end
 s.pawn.attached={item}
 assert(M.start(s,game,0))
 local copied={};for _,c in ipairs(s.playerDouble.actor.components)do copied[c.asset]=true end
 assert(copied[body.asset]and not copied[root.asset]and not copied[screen.asset])
 M.restore(s)
end)
test('temporary secondary item is not copied even when attached to full-body hand',function()
 local s,game,body=fixture()
 local held=source(s.pawn,classes.StaticMeshComponent,'PDAOnThirdPersonHand',{AttachParent=body})
 local screen=source(s.pawn,classes.StaticMeshComponent,'PDAAnimatedScreen',{AttachParent=held})
 s.pawn.ItemAppearanceComponent={SecondaryItemInHands=held}
 s.pawn.components={s.pawn.Mesh,body,held,screen}
 assert(M.start(s,game,0)and #s.playerDouble.actor.components==1,
   'secondary PDA animation cannot be retained by the cosmetic full-body snapshot')
 M.restore(s)
end)
test('cyclic cosmetic attachment remains bounded and does not hide source objects',function()
 local s,game,body=fixture()
 local a=source(s.pawn,classes.StaticMeshComponent,'CycleA')
 local b=source(s.pawn,classes.StaticMeshComponent,'CycleB',{AttachParent=a});a.AttachParent=b
 s.pawn.components={s.pawn.Mesh,body,a,b}
 assert(M.start(s,game,0)and #s.playerDouble.actor.components==1)
 M.restore(s)
end)
print('PASS player cosmetic snapshot ownership, pose, bounded discovery and lifecycle')
