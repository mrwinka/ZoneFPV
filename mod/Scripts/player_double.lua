-- A stationary cosmetic snapshot of the actual player's third-person meshes.
-- The real PC remains the simulation anchor. Never spawn another PC/Agent or
-- duplicate its inventory, AI, game-model binding or quest components.
local M={}
local here=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])')
local loader=dofile(here..'asset_loader.lua').new()
-- Exact authored shadow/full pairs from BodyMeshPrototypes. Only a matching
-- source path qualifies; no arbitrary character or inferred outfit is used.
local fullBodies,exoParts,authoredHeads,gloves={},{},{},{}
local lightGloves={ban_01=true,ban_06=true,ban_10=true,mil_01=true,sta_03=true,sta_09=true,sta_22=true,svo_01=true}
local meshRoot='/Game/_STALKER2/SkeletalMeshes/'
local function mesh(folder,name)return meshRoot..folder..'/'..name..'.'..name end
local closedHelmet=mesh('characters/sta/sta_04','SK_hea_sta_04_a')
local skifMerged=mesh('characters/full_merged','SK_SKIF_01_Full_Merged')
local exos={sta_05=true,dol_04=true,mon_05=true,sta_21=true,svo_03=true,war_02=true}
-- Only map source paths present in the cooked player inventory. Open head
-- parts need a separate face, so use a closed helmet as a visual fallback.
for _,id in ipairs({
    'ban_01','ban_06','ban_10','dol_01','dol_03','dol_04','mer_01','mil_01','mil_04',
    'mon_01','mon_03','mon_04','mon_05','sci_17','sci_18','sci_19','sel_07','skif_03',
    'sta_03','sta_04','sta_05','sta_09','sta_21','sta_22','svo_01','svo_02','svo_03','war_01','war_02'
})do
    local folder=id:match('^%a+')..'/'..id
    local full=id=='skif_03' and skifMerged or mesh('characters/'..folder,'SK_ful_'..id)
    if id~='sta_21'then fullBodies[mesh('player/'..folder,'SK_pla_'..id..'_SHA')]=full end
    if exos[id]then exoParts[full]=mesh('characters/'..folder,'SK_exo_'..id..'_a') end
    if id~='sel_07' and id~='skif_03' then
        local dedicated=id=='mon_03' or id=='sci_19'
        authoredHeads[full]=dedicated and mesh('characters/'..folder,'SK_hea_'..id..'_a') or closedHelmet
        local glove=lightGloves[id] and 'a' or (id=='mon_04' or id=='mon_05') and 'g' or 'd'
        gloves[full]=mesh('characters/_han','SK_glo_gen_01_'..glove)
    end
end
local selFull='/Game/_STALKER2/SkeletalMeshes/characters/sel/sel_07/SK_ful_sel_07.SK_ful_sel_07'
local bareFace='/Game/_STALKER2/SkeletalMeshes/characters/_fac/fac_30_19/SK_fac_30_19.SK_fac_30_19'
local rollParents={jnt_l_foot_roll='jnt_l_foot',jnt_r_foot_roll='jnt_r_foot',
    jnt_l_shoulder_roll='jnt_l_shoulder',jnt_r_shoulder_roll='jnt_r_shoulder'}
local bareHands='/Game/_STALKER2/SkeletalMeshes/characters/_han/SK_han_01_b.SK_han_01_b'
local bareSources={
    '/Game/_STALKER2/SkeletalMeshes/player/sel/sel_07/SK_pla_sel_07.SK_pla_sel_07',
    '/Game/_STALKER2/SkeletalMeshes/player/skif/skif_01/SK_pla_skif_01.SK_pla_skif_01'
}
-- Exact exported sel07/Skif-face component reference positions (centimeters).
-- Their chest/neck/head positions agree within .000106cm, but the joint axes
-- differ. The face keeps its own complete neutral pose and receives only the
-- measured body head's rigid pose delta, never the body's facial bone values.
local bareAnchors={
    {'jnt_spine_03','chest',-7.586276,0,131.308015},
    {'jnt_neck','neck',-9.673504,0,156.735318},
    {'jnt_head','head',-7.510524,0,162.745626}
}
-- Exact current shipping ECollisionChannel/ECR enumerator records: Visibility=3,
-- Block=2. TraceTypeQuery1 is0, a separate query enum (never a channel index).
local visibilityChannel,blockResponse=3,2
local classes,active={},nil
local unit={Translation={X=0,Y=0,Z=0},Rotation={X=0,Y=0,Z=0,W=1},Scale3D={X=1,Y=1,Z=1}}
local function invoke(o,k,...)return o[k](o,...)end
local function call(o,k,...)local ok,v=pcall(invoke,o,k,...);if ok then return v end end
local function attempt(o,k,...)local ok,v=pcall(invoke,o,k,...);return v,ok end
local function read(o,k)local ok,v=pcall(function()return o[k]end);if ok then return v end end
local function valid(o)return call(o,'IsValid')==true and call(o,'HasAnyFlags',0x18030)~=true end
local function unwrap(o)if valid(o)then return o end;local v=call(o,'get');if valid(v)then return v end end
local function null(o)return o==nil or call(o,'GetAddress')==0 end
local function token(o)
    if not valid(o)then return end
    local address,name,class=call(o,'GetAddress'),call(o,'GetFName'),call(o,'GetClass')
    if type(address)=='number' and address>0 and name~=nil and valid(class)then
        return {object=o,address=address,name=name,class=class}
    end
end
local function matches(t,o)
    if not t or not valid(o)or call(o,'GetAddress')~=t.address then return false end
    local ok,yes=pcall(function()return call(o,'GetFName')==t.name and call(call(o,'GetClass'),'GetAddress')==call(t.class,'GetAddress')end)
    return ok and yes
end
local function same(a,b)return valid(a)and valid(b)and call(a,'GetAddress')==call(b,'GetAddress')end
local function reflectedFunction(o,name)
    local fn=read(o,name)
    -- Missing UE4SS members are truthy TrivialObject userdata, not nil.
    -- Only a valid reflected UFunction can be invoked as a UObject method.
    if call(fn,'type')=='UFunction'and valid(fn)then return fn end
end
local function meshAsset(o)
    local asset=call(o,'GetSkinnedAsset')
    if not valid(asset)then asset=call(o,'GetSkeletalMeshAsset')end
    if not valid(asset)then asset=read(o,'SkinnedAsset')end
    if not valid(asset)then asset=read(o,'SkeletalMeshAsset')end
    if not valid(asset)then asset=read(o,'SkeletalMesh')end
    if valid(asset)then return asset end
end
local function assignSkeletalMesh(c,row,alive)
    -- The installed game reports UE 5.5: its base SkinnedMesh setter is a
    -- UFunction, whereas SetSkeletalMesh is C++-only. Older reflected setters
    -- are accepted only when the actual component resolves a valid UFunction.
    for _,name in ipairs({'SetSkinnedAssetAndUpdate','SetSkeletalMesh'})do
        local fn=reflectedFunction(c,name)
        if fn then
            if row.fullAsset then
                alive();fn(c,row.fullAsset,true);alive()
                assert(same(meshAsset(c),row.fullAsset),'player full body asset assignment failed')
                local count=call(c,'GetNumBones')
                local extraRolls=count==#row.bones+4
                local compatible=count==#row.bones or extraRolls
                alive()
                if compatible then
                    local expected={};for _,bone in ipairs(row.bones)do expected[bone.key]=bone end
                    local seen={}
                    for i=0,count-1 do
                        alive()
                        local boneName=call(c,'GetBoneName',i)
                        alive()
                        local key=type(boneName)=='string'and boneName or call(boneName,'ToString')
                        local bone=key and expected[key]
                        local parent=call(c,'GetParentBone',boneName)
                        alive()
                        parent=type(parent)=='string'and parent or call(parent,'ToString')
                        -- Four leaf roll bones in BAN/MON bodies inherit their parent pose.
                        local roll=extraRolls and key and rollParents[key]
                        if not key or seen[key] or not parent or not ((bone and parent==bone.parent)
                            or (not bone and roll and parent==roll and expected[parent])) then compatible=false;break end
                        seen[key]=true
                    end
                end
                alive()
                if compatible then row.fullAssigned=true;return name end
                -- A fully observed incompatible skeleton is not used. Restore
                -- the source mesh on this owned component before any pose write.
                row.fullIncompatible=true
            end
            alive()
            fn(c,row.asset,true)
            alive()
            assert(same(meshAsset(c),row.asset),'player cosmetic skeletal asset assignment failed: '..name)
            assert(call(c,'GetNumBones')==#row.bones,'player cosmetic skeletal bone count mismatch: '..name)
            alive()
            return name
        end
    end
    error('player cosmetic skeletal mesh setter unavailable (no reflected UFunction)')
end
local function finite(n)return type(n)=='number'and n==n and math.abs(n)<1e12 end
local function vector(v)
    local x,y,z=read(v,'X'),read(v,'Y'),read(v,'Z')
    assert(finite(x)and finite(y)and finite(z),'invalid player mesh transform')
    return {X=x,Y=y,Z=z}
end
local function transform(t)
    local q=read(t,'Rotation');local r=vector(q);r.W=read(q,'W')
    assert(finite(r.W),'invalid player mesh rotation')
    local norm=r.X*r.X+r.Y*r.Y+r.Z*r.Z+r.W*r.W
    assert(norm>.5 and norm<1.5,'invalid player mesh quaternion')
    return {Translation=vector(read(t,'Translation')),Rotation=r,Scale3D=vector(read(t,'Scale3D'))}
end
local function poseMatches(expected,actual)
    local ok,value=pcall(transform,actual);if not ok then return false end
    local plus,minus=0,0
    for _,axis in ipairs({'X','Y','Z'})do
        if math.abs(expected.Translation[axis]-value.Translation[axis])>.15
            or math.abs(expected.Scale3D[axis]-value.Scale3D[axis])>.001 then return false end
    end
    for _,axis in ipairs({'X','Y','Z','W'})do
        plus=plus+(expected.Rotation[axis]+value.Rotation[axis])^2
        minus=minus+(expected.Rotation[axis]-value.Rotation[axis])^2
    end
    return math.min(plus,minus)<.00001 -- q and -q encode the same rotation
end
local function rigid(t)
    t=transform(t);local q=t.Rotation
    local n=math.sqrt(q.X*q.X+q.Y*q.Y+q.Z*q.Z+q.W*q.W)
    for _,a in ipairs({'X','Y','Z'})do assert(math.abs(t.Scale3D[a]-1)<.001,'non-rigid unarmored pose')end
    for _,a in ipairs({'X','Y','Z','W'})do q[a]=q[a]/n end
    t.Scale3D={X=1,Y=1,Z=1};return t
end
local function quat(a,b)
    return {X=a.W*b.X+a.X*b.W+a.Y*b.Z-a.Z*b.Y,
        Y=a.W*b.Y-a.X*b.Z+a.Y*b.W+a.Z*b.X,
        Z=a.W*b.Z+a.X*b.Y-a.Y*b.X+a.Z*b.W,
        W=a.W*b.W-a.X*b.X-a.Y*b.Y-a.Z*b.Z}
end
local function rotated(q,v)
    local r=quat(quat(q,{X=v.X,Y=v.Y,Z=v.Z,W=0}),{X=-q.X,Y=-q.Y,Z=-q.Z,W=q.W})
    return {X=r.X,Y=r.Y,Z=r.Z}
end
local function composed(a,b)
    a,b=rigid(a),rigid(b);local v=rotated(a.Rotation,b.Translation)
    for _,k in ipairs({'X','Y','Z'})do v[k]=v[k]+a.Translation[k]end
    return {Translation=v,Rotation=quat(a.Rotation,b.Rotation),Scale3D={X=1,Y=1,Z=1}}
end
local function inverseRigid(a)
    a=rigid(a);local q=a.Rotation;local inverse={X=-q.X,Y=-q.Y,Z=-q.Z,W=q.W}
    return {Translation=rotated(inverse,{X=-a.Translation.X,Y=-a.Translation.Y,Z=-a.Translation.Z}),Rotation=inverse,Scale3D={X=1,Y=1,Z=1}}
end
local function boneKey(name)
    local key=type(name)=='string'and name or call(name,'ToString')
    assert(type(key)=='string'and key~='','player bone name unavailable')
    return key
end
local function boneDepth(bone,byName,depth)
    if bone.depth then return bone.depth end
    assert(not bone.visiting and depth<=128,'invalid player bone hierarchy')
    bone.visiting=true
    local value=1
    if bone.parent~='None'then
        local parent=assert(byName[bone.parent],'player bone parent unavailable')
        value=boneDepth(parent,byName,depth+1)+1
    end
    bone.visiting=nil;bone.depth=value
    return value
end
local function metadataPath(o)
    if not valid(o)then return end
    local full=call(o,'GetFullName')
    if type(full)=='string'then return full:match('^%S+%s+(/.+)$')or full end
end
local function assetPathMatches(actual,expected)
    return actual==expected or actual==expected:gsub('%.([^%./]+)$',':%1')
end
local function exactNativeClass(o,package,name)
    if not valid(o)or call(o,'IsAnyClass')~=true then return false end
    local path=metadataPath(o)
    return path=='/Script/'..package..'.'..name or path=='/Script/'..package..':'..name
end
local function exactClass(o,name)
    return exactNativeClass(o,'Engine',name)
end
local nativeSeedNames={Actor=true,MeshComponent=true,SkeletalMeshComponent=true,StaticMeshComponent=true,MaterialInstanceDynamic=true,CapsuleComponent=true}
local scopedClassNames={MeshComponent=true,SkeletalMeshComponent=true,StaticMeshComponent=true,CapsuleComponent=true}
local function scopedClass(g,name)
    if not g or not scopedClassNames[name]or not exactClass(g.nativeClassAnchor,'Actor')then return end
    -- These three shipping misses are resident UClasses, not soft assets.
    -- Use the actual Actor package and metaclass in UE4SS's exact scoped
    -- overload; a path spelling alone never supplies either argument.
    local anchor=g.nativeClassAnchor
    local package,meta=call(anchor,'GetOuter'),call(anchor,'GetClass')
    local packageClass=call(package,'GetClass')
    if metadataPath(package)~='/Script/Engine'or not exactNativeClass(meta,'CoreUObject','Class')
        or not exactNativeClass(packageClass,'CoreUObject','Package')then return end
    local anchorId,packageId,metaId,packageClassId=token(anchor),token(package),token(meta),token(packageClass)
    local function fresh()
        return matches(anchorId,anchor)and exactClass(anchor,'Actor')
            and matches(packageId,package)and metadataPath(package)=='/Script/Engine'
            and matches(metaId,meta)and exactNativeClass(meta,'CoreUObject','Class')
            and matches(packageClassId,packageClass)and exactNativeClass(packageClass,'CoreUObject','Package')
            and same(call(anchor,'GetOuter'),package)and same(call(anchor,'GetClass'),meta)
            and same(call(package,'GetClass'),packageClass)and same(call(packageClass,'GetClass'),meta)
            and same(call(meta,'GetClass'),meta)and g.pawn and matches(g.pawn,g.pawn.object)
            and g.world and matches(g.world,call(g.pawn.object,'GetWorld'))
            and call(g.pawn.object,'IsActorBeingDestroyed')~=true
    end
    if not fresh()then return end
    local ok,result=pcall(StaticFindObject,meta,package,name,true)
    if not ok or not fresh()or not exactClass(result,name)
        or not same(call(result,'GetOuter'),package)or not same(call(result,'GetClass'),meta)then return end
    return result
end
local function classRoute(g,name,route)
    if g and not g.classResolutions[name]then g.classResolutions[name]=route end
end
local function rememberNativeAncestors(g,object)
    if not valid(object)then return end
    local started=(M.clock or os.clock)()
    local candidate=call(object,'GetClass');local seen={}
    for _=1,16 do
        if not valid(candidate)or call(candidate,'IsAnyClass')~=true then break end
        local id=call(candidate,'GetAddress')
        if not finite(id)or id<=0 or id%1~=0 or seen[id]then break end;seen[id]=true
        local full=call(candidate,'GetFullName')
        local path=type(full)=='string'and(full:match('^%S+%s+(/.+)$')or full)
        local name=path and path:match('^/Script/Engine[%.:]([A-Za-z0-9_]+)$')
        if nativeSeedNames[name]then classes[name]=candidate;classRoute(g,name,'ancestor')end
        candidate=call(candidate,'GetSuperStruct')
    end
    g.classResolveMs=g.classResolveMs+((M.clock or os.clock)()-started)*1000
end
local function klass(name,optional,g)
    local started=(M.clock or os.clock)()
    local function resolved(object,route)
        classRoute(g,name,route)
        if g then g.classResolveMs=g.classResolveMs+((M.clock or os.clock)()-started)*1000 end
        return object
    end
    -- Native UClasses are resident metadata. UE4SS can expose their package
    -- separator as a colon; avoid sending a resident native class through
    -- AssetRegistry/soft loading after only the dot spelling misses.
    if exactClass(classes[name],name)then return resolved(classes[name],'cache')end
    classes[name]=nil
    -- These three classes are resident in the actual Actor's Engine package.
    -- The shipping wrapper misses both global spellings, traversing the
    -- UObject collection twice for each part class. Prefer the existing
    -- fully checked exact metadata scope; keep global/loader compatibility
    -- only when that scope cannot establish the requested class.
    local resident=scopedClass(g,name)
    if resident then classes[name]=resident;return resolved(resident,'scoped')end
    for _,path in ipairs({'/Script/Engine.'..name,'/Script/Engine:'..name})do
        local ok,o=pcall(StaticFindObject,path)
        if ok and exactClass(o,name)then classes[name]=o;return resolved(o,'resident')end
    end
    -- Preserve the existing bounded loader compatibility for a genuine miss.
    local o=loader:load('/Script/Engine.'..name)
    if exactClass(o,name)then classes[name]=o;return resolved(o,'loader')end
    resolved(nil,'unavailable')
    assert(optional,'player double class unavailable: '..name)
end
local function renderWarning(g,key,reason)
    g.renderWarnings=g.renderWarnings or{}
    if g.renderWarnings[key]then return end
    g.renderWarnings[key]=true
    if g.log then g.log('Player double: optional '..key..' unavailable; keeping cosmetic body: '..tostring(reason))end
end
local function worldRendering(g,c,skinned,alive)
    alive()
    -- These are new world primitives, never a camera viewmodel. In UE 5.5
    -- FirstPerson primitives use camera FOV/scale in the render transform.
    local firstPerson=reflectedFunction(c,'SetFirstPersonPrimitiveType')
    alive()
    if firstPerson then
        local previous=read(c,'FirstPersonPrimitiveType')
        alive()
        local ok,err=pcall(function()
            firstPerson(c,0) -- EFirstPersonPrimitiveType::None
            alive()
            assert(read(c,'FirstPersonPrimitiveType')==0,'rendering-mode readback failed')
        end)
        alive()
        if not ok then renderWarning(g,'world rendering mode',err)
        elseif type(previous)=='number'and previous~=0 then g.firstPersonChanges=g.firstPersonChanges+1 end
    else renderWarning(g,'world rendering mode','reflected setter missing')end
    if not skinned then
        -- Static attachments can deform in a material even when every bone
        -- and component tick is stopped. UE 5.5 exposes this on StaticMesh,
        -- not SkinnedMesh/PoseableMesh; do not invoke an invented base setter.
        local wpo=reflectedFunction(c,'SetEvaluateWorldPositionOffset')
        alive()
        if wpo then
            local ok,err=pcall(function()
                wpo(c,false)
                alive()
                assert(read(c,'bEvaluateWorldPositionOffset')==false,'static WPO readback failed')
            end)
            alive()
            if not ok then renderWarning(g,'static WPO suppression',err)
            else g.staticWPODisabled=g.staticWPODisabled+1 end
        else renderWarning(g,'static WPO suppression','reflected setter missing')end
    end
end
local function assignMaterial(g,c,index,material,alive)
    alive()
    if not material then c:SetMaterial(index,nil);return end
    if not valid(g.dynamicMaterialClass)or call(material,'IsA',g.dynamicMaterialClass)~=true then
        alive()
        c:SetMaterial(index,material);return
    end
    local key=assert(call(material,'GetAddress'),'player material identity unavailable')
    local frozen=g.materialCopies[key]
    if not frozen then
        -- CreateDynamicMaterialInstance returns an existing source MID as-is.
        -- Start from its immutable parent, then snapshot the complete uniform
        -- hierarchy; keeping the source MID as parent would still follow it.
        local parent,seen=material,{}
        for _=1,16 do
            if call(parent,'IsA',g.dynamicMaterialClass)~=true then break end
            local id=call(parent,'GetAddress')
            assert(id and not seen[id],'cyclic player material hierarchy');seen[id]=true
            parent=read(parent,'Parent');assert(valid(parent),'player material parent unavailable')
        end
        assert(call(parent,'IsA',g.dynamicMaterialClass)~=true,'player material hierarchy limit exceeded')
        local ok,err=pcall(function()
            alive()
            local create=assert(reflectedFunction(c,'CreateDynamicMaterialInstance'),'material factory unavailable')
            alive()
            frozen=create(c,index,parent,FName('None'))
            alive()
            assert(valid(frozen)and not same(frozen,material)and call(frozen,'IsA',g.dynamicMaterialClass)==true
                and same(read(frozen,'Parent'),parent),'material isolation failed')
            local copy=assert(reflectedFunction(frozen,'K2_CopyMaterialInstanceParameters'),'material parameter copy unavailable')
            alive()
            copy(frozen,material,true) -- bounded launch-time scalar/vector/texture snapshot
            alive()
            assert(same(call(c,'GetMaterial',index),frozen),'material assignment failed')
        end)
        alive()
        if ok then g.frozenMaterials=g.frozenMaterials+1
        else
            -- WPO suppression remains useful on static equipment even if an
            -- optional MID API is absent on a different engine build.
            frozen=material;c:SetMaterial(index,material);renderWarning(g,'material snapshot',err)
        end
        g.materialCopies[key]=frozen
    else alive();c:SetMaterial(index,frozen)end
end
local function each(list,limit,visit)
    local count=call(list,'GetArrayNum')or(type(list)=='table'and #list)
    assert(finite(count)and count>=0 and count%1==0 and count<=limit,'player mesh discovery limit exceeded')
    for i=1,count do local o=unwrap(read(list,i));if o then visit(o)end end
end
local function current(g,s)
    return s and s.playerDouble==g and matches(g.pawn,s.pawn)and matches(g.world,s.world)
        and matches(g.world,call(s.pawn,'GetWorld'))
        and call(s.pawn,'IsActorBeingDestroyed')~=true
        and(not s.pc or same(read(s.pc,'Pawn'),s.pawn)and matches(g.world,call(s.pc,'GetWorld')))
        and s.playerDouble==g
end
local function lease(g,s)assert(s.playerDouble==g and g.actor~=nil,'player copy session retired')end
local function owned(g,owner)
    if matches(g.pawn,owner)then return true end
    if not valid(g.agentClass)then return false end
    local seen={}
    for _=1,16 do
        if not valid(owner)or not matches(g.world,call(owner,'GetWorld'))
            or call(owner,'IsActorBeingDestroyed')==true or call(owner,'IsA',g.agentClass)==true then return false end
        if matches(g.pawn,owner)then return true end
        local id=call(owner,'GetAddress');if not id or seen[id]then return false end;seen[id]=true
        owner=call(owner,'GetAttachParentActor')
    end
    return false
end
local function sourceCurrent(g,row)
    local owner=call(row.object,'GetOwner')
    return matches(row.identity,row.object)and matches(row.owner,owner)and owned(g,owner)
end
local function configuredBody(g,s,rows)
    local row=rows[1];local sourcePath=metadataPath(row.asset);local fullPath
    g.bodySourceAsset=type(sourcePath)=='string'and sourcePath:sub(1,512)or 'metadata unavailable'
    g.bodyRoute=#rows~=1 and 'multiple captured parts'or g.bodySource=='rendered body'and 'rendered source'or 'unmapped shadow source'
    -- Visibility alone does not distinguish an actual outfit from a visible
    -- shadow proxy. Replace only the exact known single-mesh shadow paths.
    if #rows~=1 then return end
    for shadow,full in pairs(fullBodies)do if assetPathMatches(sourcePath,shadow)then fullPath=full;break end end
    if not fullPath then return end
    g.bodyRoute=fullPath==skifMerged and 'Skif merged fallback' or 'exact authored shadow/full pair';g.bodyFullPath=fullPath
    if fullPath==selFull then
        local arms=unwrap(read(s.pawn,'Mesh'));local asset=arms and meshAsset(arms)
        local path=metadataPath(asset)
        g.firstPersonAsset=type(path)=='string'and path:sub(1,512)or 'metadata unavailable'
        for _,expected in ipairs(bareSources)do
            if assetPathMatches(path,expected)and owned(g,call(arms,'GetOwner'))then
                row.bareSource={object=arms,identity=token(arms),owner=token(call(arms,'GetOwner')),asset=token(asset)}
                break
            end
        end
    end
    local guarded=dofile(here..'asset_loader.lua').new(function()
        return current(g,s)and sourceCurrent(g,row)and current(g,s)
    end)
    local asset,why=guarded:load(fullPath)
    assert(current(g,s)and sourceCurrent(g,row)and current(g,s),'player body source changed during asset lookup')
    if not valid(asset)or not assetPathMatches(metadataPath(asset),fullPath)or not exactClass(call(asset,'GetClass'),'SkeletalMesh')then
        g.bodyRoute='authored full asset unavailable'
        renderWarning(g,'full body asset',why or 'exact authored asset unavailable');return
    end
    row.fullAsset=asset
end
local function snapshot(g)
    local pawn=g.pawn.object;local rows,seen={},{};local totalBones=0
    local nativeShadow=unwrap(read(pawn,'ShadowMeshComponent'));local blueprintShadow=unwrap(read(pawn,'ShadowMesh'))
    local firstPerson=read(pawn,'Mesh');local body,bodyRoot=false,nil
    local secondary=unwrap(read(read(pawn,'ItemAppearanceComponent'),'SecondaryItemInHands'))
    -- These freshly owned source objects already expose their native class
    -- ancestry even when shipping StaticFindObject dot/colon lookup misses.
    -- Only exact native UClass paths populate metadata hints; no actor/asset
    -- class or constructor authority comes from a name resemblance.
    if not exactClass(classes.Actor,'Actor')then rememberNativeAncestors(g,pawn)end
    if not exactClass(classes.SkeletalMeshComponent,'SkeletalMeshComponent')or not exactClass(classes.MeshComponent,'MeshComponent')then
        local seeded={}
        for _,c in pairs({nativeShadow,blueprintShadow,firstPerson})do
            local id=valid(c)and call(c,'GetAddress')
            if id and not seeded[id]and owned(g,call(c,'GetOwner'))then
                seeded[id]=true;rememberNativeAncestors(g,c)
                if exactClass(classes.SkeletalMeshComponent,'SkeletalMeshComponent')and exactClass(classes.MeshComponent,'MeshComponent')then break end
            end
        end
    end
    local skeletal=klass('SkeletalMeshComponent',false,g);local static,staticResolved
    local function viewmodelChild(c)
        -- An animated handheld (including the PDA) need not carry the arms'
        -- owner-only flag itself. Its scene attachment still identifies it
        -- as first-person presentation. The explicitly held secondary item
        -- is temporary too, including its third-person hand animation.
        -- Freezing either into the outdoor body would retain the open/close
        -- pose after the real item vanished.
        -- This only excludes optional cosmetic copies; it grants no writes
        -- to the original component or another actor's equipment.
        local seen={}
        for _=1,16 do
            if same(c,secondary)then return true end
            -- A proven full-body root may itself follow the arms component.
            -- Its own outfit/weapon subtree remains third-person equipment.
            if same(c,bodyRoot)then return false end
            if same(c,firstPerson)then return true end
            if not valid(c)or not owned(g,call(c,'GetOwner'))then return false end
            local id=call(c,'GetAddress');if not id or seen[id]then return true end
            seen[id]=true
            local parent=read(c,'AttachParent')
            if not valid(parent)then parent=call(c,'GetAttachParent')end
            if not valid(parent)then return false end
            c=parent
        end
        return true -- optional cosmetic graph is not bounded/proven
    end
    local function capture(c,forceBody)
        c=unwrap(c);if not c then return end
        local id=call(c,'GetAddress');if seen[id]then return end
        local owner=call(c,'GetOwner');if not owned(g,owner)then return end
        local skinned=call(c,'IsA',skeletal)==true
        if forceBody and not skinned then return end
        if not skinned and not staticResolved then
            staticResolved=true
            if not exactClass(classes.StaticMeshComponent,'StaticMeshComponent')then rememberNativeAncestors(g,c)end
            static=klass('StaticMeshComponent',true,g)
        end
        if not skinned and not(valid(static)and call(c,'IsA',static)==true)then return end
        if not forceBody then
            if same(c,firstPerson)and body then return end
            if body and viewmodelChild(c)then return end
            if read(c,'bOnlyOwnerSee')==true or read(c,'bVisible')==false
                or read(c,'bHiddenInGame')==true or read(c,'bRenderInMainPass')==false then return end
        end
        local asset
        if skinned then
            asset=meshAsset(c)
        else asset=read(c,'StaticMesh')end
        if not valid(asset)then return end
        assert(#rows<32,'too many player mesh parts')
        local row={object=c,identity=assert(token(c),'player mesh identity unavailable'),
            owner=assert(token(owner),'player mesh owner unavailable'),asset=asset,skinned=skinned,
            transform=transform(c:K2_GetComponentToWorld()),materials={},bones={}}
        row.count=c:GetNumMaterials()
        assert(finite(row.count)and row.count>=0 and row.count%1==0 and row.count<=32,'invalid player material count')
        for i=0,row.count-1 do
            local material=c:GetMaterial(i)
            assert(null(material)or valid(material),'invalid player material')
            if null(material)then row.materials[i]=false else row.materials[i]=material end
        end
        if skinned then
            local n=c:GetNumBones()
            assert(finite(n)and n>0 and n%1==0 and n<=512 and totalBones+n<=2048,'invalid player skeleton')
            totalBones=totalBones+n
            -- Component-space socket getters correctly resolve modular leader
            -- poses. Do not CopyPoseFromSkeletalComponent: UE-184300 describes
            -- an unchecked source-array crash on older engine versions.
            local byName={}
            for i=0,n-1 do
                local name=c:GetBoneName(i)
                local key=boneKey(name)
                assert(not byName[key],'duplicate player bone name')
                local bone={name=name,key=key,parent=boneKey(c:GetParentBone(name)),transform=transform(c:GetSocketTransform(name,2))}
                row.bones[#row.bones+1]=bone;byName[key]=bone
            end
            for _,bone in ipairs(row.bones)do boneDepth(bone,byName,1)end
            table.sort(row.bones,function(a,b)return a.depth<b.depth end)
            -- Mesh is the game's first-person arms on this PC blueprint; an
            -- unflagged arms component must not impersonate a full body.
            if forceBody then body=true;bodyRoot=c end
        end
        assert(sourceCurrent(g,row),'player mesh changed during snapshot')
        rows[#rows+1]=row;seen[id]=true
    end
    local function rendered(c)
        return valid(c)and read(c,'bVisible')==true and read(c,'bHiddenInGame')==false
            and read(c,'bRenderInMainPass')==true and read(c,'bOnlyOwnerSee')==false
    end
    -- A native shadow component can be a dedicated low-detail, gray proxy.
    -- Prefer either explicitly known full-body source when it is actually
    -- rendered; never substitute the first-person arms or a random NPC mesh.
    for _,c in ipairs({nativeShadow or false,blueprintShadow or false})do
        if not body and rendered(c)then capture(c,true);if body then g.bodySource='rendered body'end end
    end
    if not body then capture(nativeShadow,true);if body then g.bodySource='shadow fallback'end end
    if not body then capture(blueprintShadow,true);if body then g.bodySource='blueprint body fallback'end end
    -- One bounded launch-time scan includes modular outfit pieces, not global
    -- world UObjects. First-person arms are excluded when the full body exists.
    local meshClass=klass('MeshComponent',false,g)
    each(pawn:K2_GetComponentsByClass(meshClass),128,function(c)capture(c,false)end)
    if valid(g.agentClass)then
        local attached={};local returned=pawn:GetAttachedActors(attached,true,true)
        if type(returned)=='table'then attached=returned end
        each(attached,32,function(a)
            if owned(g,a)then each(a:K2_GetComponentsByClass(meshClass),64,function(c)capture(c,false)end)end
        end)
    end
    assert(body and #rows>0,'actual player third-person body unavailable')
    return rows,totalBones
end
local function carrierCurrent(g)
    local a=g.actor
    if not matches(g.actorIdentity,a)then return false end
    local owner,ownerOK=attempt(a,'GetOwner');local parent,parentOK=attempt(a,'GetAttachParentActor')
    return matches(g.actorIdentity,a)and matches(g.world,call(a,'GetWorld'))
        and call(a,'IsActorBeingDestroyed')~=true and ownerOK and parentOK and null(owner)and null(parent)
end
local function discard(g)
    if carrierCurrent(g)then
        pcall(function()g.actor:SetActorHiddenInGame(true)end)
        pcall(function()g.actor:K2_DestroyActor()end)
    end
    g.actor=nil;g.components=nil;g.actorIdentity=nil;g.gameplay=nil;g.materialCopies=nil
    if active==g then active=nil end
end
local function componentCurrent(g,row)
    return matches(row.identity,row.object)and same(call(row.object,'GetOwner'),g.actor)
end
-- Radio originates inside this stationary body. Exempt only the current owned
-- carrier from LOS; the physical drone sweep continues to collide with it.
function M.radioActor(s)
    local g=s and s.playerDouble
    if g and active==g and g.status=='active' and current(g,s)and carrierCurrent(g)
        and(not g.collider or componentCurrent(g,g.collider))and current(g,s)and carrierCurrent(g)
        and s.playerDouble==g then return g.actor end
end
local function bareCurrent(g,row)
    local arms=row.bareSource
    return arms and sourceCurrent(g,row)and sourceCurrent(g,arms)and matches(arms.asset,meshAsset(arms.object))
end
local function referenceAnchors(c,face,alive)
    local expected=face and {chest='root_head',neck='chest',head='neck'}or{jnt_spine_03='jnt_spine_02',jnt_neck='jnt_spine_03',jnt_head='jnt_neck'}
    local result={}
    for _,anchor in ipairs(bareAnchors)do
        local name=anchor[face and 2 or 1]
        if alive then alive()end
        local parent=c:GetParentBone(FName(name));if alive then alive()end
        local parentKey=boneKey(parent);if alive then alive()end
        -- FName identity ignores letter case; keep the complete name, including any numeric suffix.
        assert(parentKey:lower()==expected[name],
            'unarmored reference ancestry differs: '..name..' parent='..parentKey..' expected='..expected[name])
        local value=c:GetBoneTransformByName(FName(name),1);if alive then alive()end
        local pose=rigid(value);local v=pose.Translation
        assert(math.abs(v.X-anchor[3])<.05 and math.abs(v.Y-anchor[4])<.05 and math.abs(v.Z-anchor[5])<.05,
            'unarmored reference geometry differs')
        result[name]=pose
    end
    return result
end
local function createBarePart(g,s,body,poseClass,path,face)
    local component;local count=0
    local function alive()
        assert(current(g,s)and bareCurrent(g,body)and carrierCurrent(g)
            and(not component or componentCurrent(g,component)),'unarmored player source or part ownership changed')
    end
    local ok,why=pcall(function()
        alive();assert(not face or body.referenceHead,'unarmored body reference anchor unavailable')
        local guarded=dofile(here..'asset_loader.lua').new(function()return current(g,s)and bareCurrent(g,body)and carrierCurrent(g)end)
        local asset,reason
        if face then asset,reason=guarded:loadReflected(path)else asset,reason=guarded:load(path)end
        alive()
        assert(valid(asset)and assetPathMatches(metadataPath(asset),path)and exactClass(call(asset,'GetClass'),'SkeletalMesh'),
            reason or 'exact authored unarmored part unavailable')
        local identity=assert(token(asset),'unarmored part asset identity unavailable')
        local c=g.actor:AddComponentByClass(poseClass,false,unit,true)
        assert(valid(c)and same(call(c,'GetOwner'),g.actor),'unarmored part component ownership unavailable')
        component={object=c,identity=assert(token(c),'unarmored part component identity unavailable')}
        g.components[#g.components+1]=component
        alive();c:SetVisibility(false,false);alive();c:SetHiddenInGame(false,false)
        alive();c:SetMobility(2);alive();c:SetCollisionEnabled(0);alive();c:SetGenerateOverlapEvents(false)
        alive();c:SetOwnerNoSee(false);alive();c:SetOnlyOwnerSee(false)
        worldRendering(g,c,true,alive)
        local assigned=false
        for _,name in ipairs({'SetSkinnedAssetAndUpdate','SetSkeletalMesh'})do
            local fn=reflectedFunction(c,name)
            if fn then alive();assert(matches(identity,asset),'unarmored part asset changed');fn(c,asset,true);alive();assigned=true;break end
        end
        assert(assigned and same(meshAsset(c),asset),'unarmored part assignment failed')
        count=c:GetNumBones();alive()
        assert(finite(count)and count>0 and count%1==0 and count<=512,'unarmored part skeleton unavailable')
        local selected,faceReference={},nil
        if face then
            assert(count>=120,'unarmored facial skeleton differs')
        else
            assert(count<=#body.bones,'unarmored hand skeleton size differs')
            local expected={};for _,b in ipairs(body.bones)do expected[b.key]=b end
            for i=0,count-1 do
                alive();local name=c:GetBoneName(i);alive();local key=boneKey(name);local b=expected[key]
                local parent=c:GetParentBone(name);alive()
                assert(b and not selected[key]and boneKey(parent)==b.parent,'unarmored hand bones or parents differ')
                selected[key]=true
            end
        end
        alive();c.VisibilityBasedAnimTickOption=0;alive();c:SetCastShadow(true)
        alive();g.actor:FinishAddComponent(c,false,unit);alive()
        assert(same(meshAsset(c),asset)and c:GetNumBones()==count,'unarmored part changed during registration')
        if face then
            -- The authored face is already in the body's reference component
            -- frame. Rotate/translate that whole frame by the captured head
            -- delta; its 120 facial bones keep their own reference axes.
            faceReference=referenceAnchors(c,true,alive);alive()
            local head
            for _,b in ipairs(body.bones)do if b.key=='jnt_head'then head=b.transform;break end end
            assert(head,'captured player head pose unavailable')
            local world=composed(body.transform,composed(head,inverseRigid(body.referenceHead)))
            alive();c:K2_SetWorldTransform(world,false,{},true);alive()
            assert(poseMatches(world,c:K2_GetComponentToWorld()),'unarmored face world anchor verification failed')
            for name,pose in pairs(faceReference)do alive();assert(poseMatches(pose,c:GetBoneTransformByName(FName(name),1)),'facial reference pose changed')end
        else
            alive();c:K2_SetWorldTransform(body.transform,false,{},true)
            for _,b in ipairs(body.bones)do if selected[b.key]then alive();c:SetBoneTransformByName(b.name,b.transform,1)end end
            for _,b in ipairs(body.bones)do if selected[b.key]then alive();assert(poseMatches(b.transform,c:GetBoneTransformByName(b.name,1)),'unarmored hand pose verification failed')end end
        end
        alive();c:SetComponentTickEnabled(true);alive();c:SetVisibility(true,false);alive()
    end)
    if not ok then
        if component and carrierCurrent(g)and componentCurrent(g,component)then
            pcall(function()component.object:SetVisibility(false,false)end)
            if carrierCurrent(g)and componentCurrent(g,component)then pcall(function()component.object:SetComponentTickEnabled(false)end)end
        end
        if component and g.components and not componentCurrent(g,component)then
            for i,v in ipairs(g.components)do if v==component then table.remove(g.components,i);break end end
        end
        renderWarning(g,face and 'unarmored face'or 'unarmored hands',why)
        return 0,0
    end
    return 1,count
end
local function createUnarmored(g,s,rows,poseClass)
    g.handsParts,g.handsBones,g.handsRoute=0,0,'no qualified authored bare hands'
    local body=rows[1]
    if #rows~=1 or not body.fullAssigned or g.bodyFullPath~=selFull or not body.bareSource then return end
    local started=(M.clock or os.clock)()
    g.headPath=bareFace;g.handsPath=bareHands
    g.headParts,g.headBones=createBarePart(g,s,body,poseClass,bareFace,true)
    g.headRoute=g.headParts==1 and 'named Skif face; reflected AssetRegistry FNames; measured sel07 head delta; neutral facial reference'or 'unarmored face unavailable'
    g.handsParts,g.handsBones=createBarePart(g,s,body,poseClass,bareHands,false)
    g.handsRoute=g.handsParts==1 and 'authored sel07 bare hands; captured body pose'or 'unarmored hands unavailable'
    g.headMs=g.headMs+math.max(0,((M.clock or os.clock)()-started)*1000)
end
local function attachPosePart(g,s,body,poseClass,path,servo)
    local component
    local hands=path==g.handsPath
    local kind=hands and 'armor hands' or servo and 'exo servos' or 'authored head'
    local function alive()
        assert(current(g,s)and sourceCurrent(g,body)and carrierCurrent(g)
            and(not component or componentCurrent(g,component)),'player part pose source or ownership changed')
    end
    local ok,why=pcall(function()
        alive()
        local guarded=dofile(here..'asset_loader.lua').new(function()
            return current(g,s)and sourceCurrent(g,body)and carrierCurrent(g)
        end)
        local asset,reason=guarded:load(path)
        alive()
        assert(valid(asset)and assetPathMatches(metadataPath(asset),path)
            and exactClass(call(asset,'GetClass'),'SkeletalMesh'),reason or 'exact authored part unavailable')
        local assetIdentity=assert(token(asset),'player part asset identity unavailable')
        local c=g.actor:AddComponentByClass(poseClass,false,unit,true)
        assert(valid(c)and same(call(c,'GetOwner'),g.actor),'player part component ownership unavailable')
        component={object=c,identity=assert(token(c),'player part identity unavailable')}
        g.components[#g.components+1]=component
        alive();c:SetVisibility(false,false);alive();c:SetHiddenInGame(false,false)
        alive();c:SetMobility(2);alive();c:SetCollisionEnabled(0);alive();c:SetGenerateOverlapEvents(false)
        alive();c:SetOwnerNoSee(false);alive();c:SetOnlyOwnerSee(false)
        worldRendering(g,c,true,alive)
        local assigned=false
        for _,name in ipairs({'SetSkinnedAssetAndUpdate','SetSkeletalMesh'})do
            local fn=reflectedFunction(c,name)
            if fn then
                alive();assert(matches(assetIdentity,asset),'player part asset changed before assignment')
                fn(c,asset,true);alive();assigned=true;break
            end
        end
        assert(assigned and same(meshAsset(c),asset),'player part asset assignment failed')
        local count=c:GetNumBones();alive()
        assert(finite(count)and count>0 and count%1==0 and (count<=#body.bones or (servo and count<=1024)),'player part skeleton size differs')
        local expected,selected={},{}
        for _,bone in ipairs(body.bones)do expected[bone.key]=bone end
        -- Read-only bone enumeration: check the component on each read,
        -- renew full ownership every eight bones and before any mutation.
        for i=0,count-1 do
            if i%8==0 then alive()else lease(g,s);assert(valid(c))end
            local name=c:GetBoneName(i);lease(g,s);assert(valid(c))
            local key=boneKey(name);local bone=expected[key]
            local parent=c:GetParentBone(name);lease(g,s)
            if bone or not servo then
                assert(bone and not selected[key]and boneKey(parent)==bone.parent,'player part bone names or parents differ')
                selected[key]=true
            end
        end
        assert(next(selected),'no matching pose bones')
        -- Keep the helmet asset's own materials. Its transform and each proven
        -- component-space bone come from the captured body, never a bind pose.
        alive();c.VisibilityBasedAnimTickOption=0
        alive();c:SetCastShadow(true);alive();g.actor:FinishAddComponent(c,false,unit)
        alive();assert(same(meshAsset(c),asset)and c:GetNumBones()==count,'player part asset changed during registration')
        alive();c:K2_SetWorldTransform(body.transform,false,{},true)
        for _,bone in ipairs(body.bones)do
            if selected[bone.key]then alive();c:SetBoneTransformByName(bone.name,bone.transform,1)end
        end
        for _,bone in ipairs(body.bones)do
            if selected[bone.key]then
                lease(g,s);assert(valid(c));assert(poseMatches(bone.transform,c:GetBoneTransformByName(bone.name,1)),'player part pose verification failed')
            end
        end
        alive();c:SetComponentTickEnabled(true);alive();c:SetVisibility(true,false);alive()
        if hands then
            g.handsParts,g.handsBones=1,count
            g.handsRoute=path==bareHands and 'bare hands fallback; captured body pose' or 'armor gloves; captured body pose'
            return
        end
        if servo then g.servoParts=1;return end
        g.headParts,g.headBones,g.headRoute=1,count,'armor helmet; captured body pose'
    end)
    if not ok then
        -- An optional asset/bone mismatch must not remove the qualified body.
        -- A failed owned part stays hidden in the carrier and is frozen and
        -- destroyed with it. Reused/transferred components receive no cleanup.
        if component and carrierCurrent(g)and componentCurrent(g,component)then
            pcall(function()component.object:SetVisibility(false,false)end)
            if carrierCurrent(g)and componentCurrent(g,component)then pcall(function()component.object:SetComponentTickEnabled(false)end)end
        end
        if component and g.components and not componentCurrent(g,component)then
            for i,row in ipairs(g.components)do if row==component then table.remove(g.components,i);break end end
        end
        if not servo and not hands then g.headRoute='authored helmet unavailable'end
        renderWarning(g,kind..' '..path:match('[^.]+$'),why)
    end
end
local function createAuthoredHead(g,s,rows,poseClass)
    g.headParts,g.headBones,g.headMs=0,0,0
    g.headRoute=#rows~=1 and 'captured modular parts; no authored addition'or 'no qualified authored head'
    local body=rows[1]
    if #rows~=1 or not body.skinned then return end
    local full=body.fullAssigned and g.bodyFullPath
    if not full then
        -- A single rendered torso (including STA-21) may already be colored.
        local source=metadataPath(body.asset)
        for candidate in pairs(authoredHeads)do
            if assetPathMatches(source,candidate)then full=candidate;break end
        end
    end
    local path=authoredHeads[full]
    if not path then return end
    local exo=exoParts[full]
    g.headPath=path
    g.handsPath=gloves[full]
    local started=(M.clock or os.clock)()
    attachPosePart(g,s,body,poseClass,path,false)
    if g.headParts==0 and path~=closedHelmet then
        g.headPath=closedHelmet
        attachPosePart(g,s,body,poseClass,closedHelmet,false)
    end
    if exo then
        g.servoParts=0
        attachPosePart(g,s,body,poseClass,exo,true)
        g.headRoute=g.headRoute..'; servo parts='..g.servoParts..'; servo asset='..exo
    end
    g.headMs=math.max(0,((M.clock or os.clock)()-started)*1000)
end
local function captureCapsule(g,s)
    local c=unwrap(read(s.pawn,'CapsuleComponent'))
    assert(c and same(call(c,'GetOwner'),s.pawn),'player capsule owner unavailable')
    local id=assert(token(c),'player capsule identity unavailable')
    local radius,height=call(c,'GetUnscaledCapsuleRadius'),call(c,'GetUnscaledCapsuleHalfHeight')
    local profile=call(c,'GetCollisionProfileName')
    local name=type(profile)=='string'and profile or call(profile,'ToString')
    assert(finite(radius)and finite(height)and radius>0 and height>=radius and height<=1000,'invalid player capsule size')
    assert(type(name)=='string'and name~=''and name~='None','player capsule collision profile unavailable')
    local row={source=c,identity=id,radius=radius,halfHeight=height,profile=profile,transform=transform(c:K2_GetComponentToWorld())}
    rememberNativeAncestors(g,c);row.class=klass('CapsuleComponent',false,g)
    assert(current(g,s)and matches(id,c)and same(read(s.pawn,'CapsuleComponent'),c)
        and same(call(c,'GetOwner'),s.pawn),'player capsule changed during snapshot')
    return row
end
local function createCapsule(g,s,row)
    assert(current(g,s)and carrierCurrent(g),'player copy changed before collider')
    local c=g.actor:AddComponentByClass(row.class,false,unit,true)
    lease(g,s)
    local copy={object=c,identity=assert(token(c),'player copy capsule identity unavailable')}
    assert(componentCurrent(g,copy),'player copy capsule owner unavailable')
    g.components[#g.components+1]=copy;g.collider=copy
    c:SetMobility(2);lease(g,s)
    c:SetCapsuleSize(row.radius,row.halfHeight,false);lease(g,s)
    c:SetCollisionProfileName(row.profile,false);lease(g,s)
    c:SetCollisionEnabled(3);lease(g,s) -- QueryAndPhysics, stationary owned shape.
    c:SetGenerateOverlapEvents(false);lease(g,s)
    c:SetHiddenInGame(true,false);lease(g,s)
    c:SetVisibility(false,false);lease(g,s)
    g.actor:FinishAddComponent(c,false,unit);lease(g,s)
    -- A Player capsule normally ignores Visibility and other Player objects.
    -- The stationary owned copy must participate in the drone's world query;
    -- preserve its inherited profile/object type and every other response.
    c:SetCollisionEnabled(3);lease(g,s)
    c:SetCollisionResponseToChannel(visibilityChannel,blockResponse);lease(g,s)
    g.colliderVisibility=c:GetCollisionResponseToChannel(visibilityChannel);lease(g,s)
    assert(g.colliderVisibility==blockResponse,'player copy Visibility response unavailable')
    local profile=c:GetCollisionProfileName();lease(g,s)
    g.colliderProfile=type(profile)=='string'and profile or call(profile,'ToString')
    local objectType=reflectedFunction(c,'GetCollisionObjectType')
    if objectType then g.colliderObjectType=objectType(c);lease(g,s)end
    c:K2_SetWorldTransform(row.transform,false,{},true);lease(g,s)
    c:SetComponentTickEnabled(false)
    assert(current(g,s)and carrierCurrent(g)and componentCurrent(g,copy),'player copy collider changed')
end
local function verifyCollider(g,s)
    if not g.collisionWanted then return end
    assert(current(g,s)and carrierCurrent(g)and g.collider and componentCurrent(g,g.collider),'player copy collider changed before enable')
    local c=g.collider.object
    g.colliderEnabled=c:GetCollisionEnabled();lease(g,s)
    g.colliderVisibility=c:GetCollisionResponseToChannel(visibilityChannel);lease(g,s)
    assert(g.colliderEnabled==3 and g.colliderVisibility==blockResponse,'player copy effective collision unavailable')
end
function M.restore(s)
    local g=s and s.playerDouble
    if not g then return end
    discard(g);s.playerDouble=nil
end
function M.abandon(s)
    -- A departed epoch cannot prove that any retained native pointer is ours.
    -- Forget the private active carrier before the next flight can clean it
    -- up; normal verified same-world exits still use restore().
    local g=s and s.playerDouble or active
    if g then
        if active==g then active=nil end
        g.actor=nil;g.components=nil;g.actorIdentity=nil;g.gameplay=nil;g.materialCopies=nil
        g.pawn=nil;g.world=nil;g.log=nil;g.status='abandoned'
    end
    if s then s.playerDouble=nil end
end
function M.start(s,gameplay,now,log,collisionEnabled)
    if s.playerDouble then return s.playerDouble.status=='active',s.playerDouble.error end
    if active then discard(active)end
    local g={pawn=token(s.pawn),world=token(s.world),status='preparing',components={},log=log,materialCopies={},frozenMaterials=0,classResolutions={},classResolveMs=0,
        firstPersonChanges=0,staticWPODisabled=0,collisionWanted=collisionEnabled==true}
    s.playerDouble=g
    local ok,err=pcall(function()
        assert(g.pawn and g.world and current(g,s),'player snapshot world unavailable')
        if type(StaticFindObject)=='function'then
            local found,agent=pcall(StaticFindObject,'/Script/Stalker2.Agent')
            if found and valid(agent)then g.agentClass=agent end
        end
        if not exactClass(classes.Actor,'Actor')then rememberNativeAncestors(g,s.pawn)end
        local actorClass=klass('Actor',false,g)
        g.nativeClassAnchor=actorClass
        local rows,bones=snapshot(g)
        -- Static accessories retain their materials and transforms in rows.
        -- Only other skinned meshes can indicate a modular character pose.
        local bodyRows={}
        for _,row in ipairs(rows)do
            if row.skinned then bodyRows[#bodyRows+1]=row end
        end
        configuredBody(g,s,bodyRows)
        local capsule
        if collisionEnabled~=nil then
            local got,value=pcall(captureCapsule,g,s)
            if got then capsule=value
            else g.collisionWanted=false;g.collisionUnavailable=true;renderWarning(g,'physical capsule',value)end
        end
        if not exactClass(classes.MaterialInstanceDynamic,'MaterialInstanceDynamic')then
            local seeds,seen=0,{}
            for _,row in ipairs(rows)do
                assert(sourceCurrent(g,row),'player material source changed before metadata')
                for index=0,row.count-1 do
                    local material=row.materials[index];local id=material and call(material,'GetAddress')
                    if id and not seen[id]and seeds<16 then
                        seen[id]=true;seeds=seeds+1;rememberNativeAncestors(g,material)
                    end
                    if exactClass(classes.MaterialInstanceDynamic,'MaterialInstanceDynamic')or seeds>=16 then break end
                end
                if exactClass(classes.MaterialInstanceDynamic,'MaterialInstanceDynamic')or seeds>=16 then break end
            end
        end
        g.dynamicMaterialClass=klass('MaterialInstanceDynamic',true,g)
        local poseClass=klass('PoseableMeshComponent',false,g)
        if log then
            local routes={}
            for _,name in ipairs({'Actor','MeshComponent','SkeletalMeshComponent','StaticMeshComponent','MaterialInstanceDynamic','PoseableMeshComponent'})do
                if g.classResolutions[name]then routes[#routes+1]=name..'='..g.classResolutions[name]end
            end
            log(string.format('Player double native classes: total_ms=%.3f routes=%s',g.classResolveMs,table.concat(routes,';')))
        end
        assert(current(g,s)and exactClass(actorClass,'Actor'),'player source changed before cosmetic carrier')
        g.actor=gameplay:BeginDeferredActorSpawnFromClass(s.pawn,actorClass,rows[1].transform,1,nil,0)
        assert(valid(g.actor),'player cosmetic carrier spawn failed')
        g.actorIdentity=assert(token(g.actor),'player cosmetic carrier identity unavailable')
        assert(current(g,s)and carrierCurrent(g),'player cosmetic carrier ownership unavailable')
        active=g
        g.actor:SetActorEnableCollision(false);g.actor:SetActorHiddenInGame(true);g.actor:SetActorTickEnabled(false)
        gameplay:FinishSpawningActor(g.actor,rows[1].transform,0)
        for _,row in ipairs(rows)do
            assert(current(g,s)and sourceCurrent(g,row)and carrierCurrent(g),'player source changed before copy')
            local c=g.actor:AddComponentByClass(row.skinned and poseClass or klass('StaticMeshComponent'),false,unit,true)
            assert(valid(c)and same(call(c,'GetOwner'),g.actor),'player cosmetic mesh creation failed')
            local component={object=c,identity=assert(token(c),'player cosmetic mesh identity unavailable')}
            g.components[#g.components+1]=component
            c:SetMobility(2);c:SetCollisionEnabled(0);c:SetGenerateOverlapEvents(false)
            c:SetVisibility(false,false);c:SetHiddenInGame(false,false)
            c:SetOwnerNoSee(false);c:SetOnlyOwnerSee(false)
            worldRendering(g,c,row.skinned,function()lease(g,s)end)
            if row.skinned then
                -- AlwaysTickPoseAndRefreshBones also refreshes this owned
                -- component while the carrier is hidden during preparation.
                c.VisibilityBasedAnimTickOption=0
                g.meshSetter=assignSkeletalMesh(c,row,function()lease(g,s)end)
            else assert(c:SetStaticMesh(row.asset)==true,'player cosmetic static mesh assignment failed')end
            if row.fullAssigned then
                -- Keep the full asset's own colored material slots. Shadow
                -- overrides belong only to the proxy and must not replace them.
                g.bodySource='configured full body; default materials'
            else
                if row.fullIncompatible then renderWarning(g,'full body skeleton','bone names or parents differ; captured source retained')end
                for i=0,row.count-1 do assignMaterial(g,c,i,row.materials[i]or nil,function()lease(g,s)end)end
            end
            c:SetCastShadow(true)
            g.actor:FinishAddComponent(c,false,unit)
            if row.fullAssigned and row.bareSource and g.bodyFullPath==selFull then
                local function alive()
                    assert(current(g,s)and bareCurrent(g,row)and carrierCurrent(g)and componentCurrent(g,component),
                        'unarmored body source or ownership changed during reference read')
                end
                local yes,anchors=pcall(referenceAnchors,c,false,alive)
                if yes then row.referenceHead=anchors.jnt_head
                else renderWarning(g,'unarmored reference',anchors)end
                alive()
            end
            c:K2_SetWorldTransform(row.transform,false,{},true)
            -- UE 5.5's setter and getter build FA2CSPose from current local
            -- BoneSpaceTransforms, so parent-first writes and immediate CPU
            -- roundtrip verification do not depend on a stale render cache.
            for _,bone in ipairs(row.bones)do lease(g,s);c:SetBoneTransformByName(bone.name,bone.transform,1)end
            for _,bone in ipairs(row.bones)do
                lease(g,s)
                assert(poseMatches(bone.transform,c:GetBoneTransformByName(bone.name,1)),
                    'player cosmetic pose verification failed')
            end
            -- Dirty pose data still needs a native tick to reach the renderer.
            c:SetComponentTickEnabled(row.skinned)
            c:SetVisibility(true,false)
        end
        createAuthoredHead(g,s,bodyRows,poseClass)
        if g.handsPath then
            g.handsParts,g.handsBones,g.handsRoute=0,0,'armor hands unavailable'
            local preferred,lastAttempt=g.handsPath,nil
            local fallback=mesh('characters/_han','SK_glo_gen_01_d')
            for _,candidate in ipairs({preferred,fallback,bareHands})do
                if candidate~=lastAttempt then
                    lastAttempt=candidate
                    g.handsPath=candidate
                    attachPosePart(g,s,bodyRows[1],poseClass,candidate,false)
                    if g.handsParts==1 then break end
                end
            end
        else
            createUnarmored(g,s,bodyRows,poseClass)
        end
        if capsule then createCapsule(g,s,capsule)end
        assert(current(g,s)and carrierCurrent(g),'player snapshot cancelled during creation')
        g.gameplay=gameplay;g.poseStartTime=gameplay:GetTimeSeconds(s.pawn)
        assert(finite(g.poseStartTime),'player cosmetic world time unavailable')
        g.status='active';g.nextCheck=(now or 0)+.2;g.pendingFreeze=true;g.parts=#rows;g.bones=bones
        if log then log('Player double: '..g.parts..' actual mesh parts / '..bones..' bones captured at launch; '..tostring(g.meshSetter)
            ..'; frozen material instances='..g.frozenMaterials..'; static WPO disabled='..g.staticWPODisabled..'; viewmodel flags reset='..g.firstPersonChanges
            ..'; source='..tostring(g.bodySource)..'; source asset='..tostring(g.bodySourceAsset)..'; body route='..tostring(g.bodyRoute)
            ..'; full asset='..tostring(g.bodyFullPath)..'; physical capsule='..tostring(capsule~=nil)
            ..'; authored head parts='..g.headParts..'; head bones='..g.headBones..'; head route='..g.headRoute..'; head asset='..tostring(g.headPath)
            ..'; first person asset='..tostring(g.firstPersonAsset)..'; authored hands='..g.handsParts..'; hand bones='..g.handsBones
            ..'; hand route='..g.handsRoute..'; hand asset='..tostring(g.handsPath)
            ..'; head setup ms='..string.format('%.3f',g.headMs)
            ..'; collision wanted='..tostring(g.collisionWanted)..'; capsule profile='..tostring(g.colliderProfile)
            ..'; capsule object type='..tostring(g.colliderObjectType)..'; Visibility response='..tostring(g.colliderVisibility))end
    end)
    if not ok then
        discard(g);g.status='unavailable';g.error=tostring(err)
        if log then log('Player double unavailable: '..g.error)end
        return false,g.error
    end
    return true
end
function M.update(s,now,collisionEnabled)
    local g=s and s.playerDouble
    if g and type(collisionEnabled)=='boolean'then g.collisionWanted=collisionEnabled and not g.collisionUnavailable end
    if g and g.status=='active'and not g.pendingFreeze and g.collisionApplied~=g.collisionWanted then
        if not current(g,s)or not carrierCurrent(g)or g.collisionWanted and(not g.collider or not componentCurrent(g,g.collider))then
            discard(g);g.status='retired';return
        end
        g.actor:SetActorEnableCollision(g.collisionWanted);verifyCollider(g,s);g.collisionApplied=g.collisionWanted
    end
    if not g or g.status~='active'or now<g.nextCheck then return end
    if not current(g,s)or not carrierCurrent(g)then discard(g);g.status='retired';return end
    g.nextCheck=now+.5
    if not g.pendingFreeze then return end
    local ok,err=pcall(function()
        local worldTime=g.gameplay:GetTimeSeconds(s.pawn)
        assert(finite(worldTime),'player cosmetic world time unavailable')
        if worldTime<=g.poseStartTime then
            g.nextCheck=now+.1;return -- real-clock menu pauses do not settle a native pose
        end
        -- Two post-start progress samples ensure a complete native world tick
        -- between callbacks, without a fixed delay in slowed/frozen world time.
        if not g.firstPoseAdvance then g.firstPoseAdvance=worldTime;g.nextCheck=now+.1;return end
        if worldTime<=g.firstPoseAdvance then g.nextCheck=now+.1;return end
        for _,row in ipairs(g.components)do
            assert(componentCurrent(g,row),'player cosmetic component changed')
            row.object:SetComponentTickEnabled(false)
        end
        assert(carrierCurrent(g),'player cosmetic carrier changed')
        lease(g,s);g.actor:SetActorHiddenInGame(false);lease(g,s)
        g.actor:SetActorEnableCollision(g.collisionWanted);lease(g,s)
        verifyCollider(g,s)
        g.collisionApplied=g.collisionWanted;g.pendingFreeze=false
        g.gameplay=nil;g.poseStartTime=nil;g.firstPoseAdvance=nil
        if g.log then g.log('Player double: launch pose verified; cosmetic body visible, component ticks stopped; collision applied='
            ..tostring(g.collisionApplied)..'; capsule enabled='..tostring(g.colliderEnabled)..'; Visibility response='..tostring(g.colliderVisibility))end
        g.log=nil
    end)
    if not ok then
        discard(g);g.status='unavailable';g.error=tostring(err)
        if g.log then g.log('Player double unavailable: '..g.error)end
        g.log=nil
        return false,g.error
    end
end
return M
