local vision=dofile('mod/Scripts/vision.lua')
-- Existing cases exercise complete material transactions and fixed-time mode
-- changes. Drive those with a generous deterministic scheduler; the dense
-- work/cancellation cases below restore and verify the shipping frame cap.
local defaultWorkSteps={steps=vision.WORK_STEPS,arrays=vision.ARRAY_QUERIES}
vision.WORK_STEPS=4096
vision.ARRAY_QUERIES=4096
local settings=dofile('mod/Scripts/vision_settings.lua')
local nextId,nativeTouches=0,0
vision.fixtureNativeCost=0;vision.fixtureNativeTime=0
local function object(fields)
    nextId=nextId+1;local o=fields or {};o.id=nextId;o.alive=true
    function o:IsValid()
        if vision.fixtureNativeState and coroutine.running()~=vision.fixtureNativeState then
            vision.fixtureNativeErrors=(vision.fixtureNativeErrors or 0)+1
            error('[process_lua_function] lua state has no instance inside lua_instances unordered map')
        end
        nativeTouches=nativeTouches+1;vision.fixtureNativeTime=vision.fixtureNativeTime+vision.fixtureNativeCost;return self.alive
    end
    function o:GetAddress()nativeTouches=nativeTouches+1;vision.fixtureNativeTime=vision.fixtureNativeTime+vision.fixtureNativeCost;return self.id end
    o.fname='VisionFixture_'..o.id
    function o:GetFName()return self.fname end
    function o:GetClass()return self.class or self end
    function o:GetAttachParent()return self.parent end
    function o:IsA()return self.agent==true end
    function o:type()return 'UObject'end
    return o
end
local function array(values)
    local data=values or {}
    return setmetatable({}, {__len=function()return #data end,
        __index=function(_,key)
            if key=='GetArrayNum' then return function()return #data end end
            if key=='Empty' then return function()data={}end end
            return data[key]
        end,__newindex=function(_,key,value)
            assert(type(key)=='number' and key>=1)
            -- Mirror UE4SS struct setters: missing/nil fields retain existing
            -- storage. Nulling a native Object requires its direct setter.
            local row=data[key] or {Weight=0}
            for field,v in pairs(value)do row[field]=v end
            data[key]=row
        end})
end
local function vec(v)return {X=v,Y=v+.1,Z=v+.2,W=v+.3}end
local function clone(v)local r={};for k,x in pairs(v)do r[k]=type(x)=='table' and clone(x) or x end;return r end
local null=object();null.alive=false;null.id=0
local world=object();local logs={};local loaded={};local materials={};local lutClients={}
local rendering=object();local materialLibrary=object()
function materialLibrary:CreateDynamicMaterialInstance(ctx,parent,name,flags)
    assert(ctx==world and (parent==loaded[vision.assets.surface_compensated.path]
        or parent==loaded[vision.assets.surface_lit.path] or parent==loaded[vision.assets.silhouette.path]
        or parent==loaded[vision.assets.emissive_fallback.path] or parent==loaded[vision.assets.uniform_emissive.path]) and flags==0)
    local mid=object({parameters={}})
    function mid:SetVectorParameterValue(key,value)self.parameters[key]=value end
    function mid:SetScalarParameterValue(key,value)self.parameters[key]=value end
    function mid:K2_GetVectorParameterValue(key)return self.parameters[key]end
    function mid:K2_GetScalarParameterValue(key)return self.parameters[key]end
    function mid:SetTextureParameterValue(key,value)self.parameters[key]=value end
    function mid:K2_GetTextureParameterValue(key)return self.parameters[key]end
    materials[#materials+1]=mid;return mid
end
loaded['/Script/Engine.Default__KismetRenderingLibrary']=rendering
loaded['/Script/Engine.Default__KismetMaterialLibrary']=materialLibrary
loaded[vision.assets.silhouette.path]=object({bUsedWithSkeletalMesh=true})
-- Ownership/lifecycle cases explicitly exercise the legacy-parent fallback;
-- Focused tests register the compensated or glTF lit parent separately. Both
-- stay unavailable here so ownership/lifecycle cases still prove fallback.
loaded[vision.assets.uniform_emissive.path]=object({bUsedWithSkeletalMesh=true})
loaded[vision.assets.emissive_fallback.path]=object()
loaded[vision.assets.silhouette.white_texture]=object()
loaded['/Script/Engine.MeshComponent']=object()
loaded['/Script/Engine.MeshComponent'].IsAnyClass=function()return true end
loaded['/Script/Engine.MeshComponent'].GetFullName=function()return 'Class /Script/Engine.MeshComponent'end
loaded['/Script/Stalker2.Agent']=object()
loaded['/Script/Stalker2.Agent'].IsAnyClass=function()return true end
loaded['/Script/Stalker2.Agent'].GetFullName=function()return 'Class /Script/Stalker2.Agent'end
StaticFindObject=function(path)return loaded[path] or null end
LoadAsset=function(path)return loaded[path] or null end
FName=function(name)return name end
FindAllOf=function()error('vision may not perform global object searches')end
vision.clock=function()return 0 end
vision.lut={new=function(ctx,library)
    assert(ctx==world and library==rendering)
    local client={updates=0,destroyed=0,entries={}}
    function client:texture(mode)
        self.mode=mode
        local e=self.entries[mode] or {updates=0};self.entries[mode]=e
        if e.updates>=3 then return e.rt,'ready'end
        return nil,'pending',e.rt
    end
    function client:update()
        self.updates=self.updates+1
        local e=self.entries[self.mode];e.updates=e.updates+1;e.rt=e.rt or object();self.rt=e.rt
        if self.failure then return nil,'test LUT failure'end
        return e.updates>=3,e.updates>=3 and 'ready' or 'pending'
    end
    function client:destroy()self.destroyed=self.destroyed+1 end
    lutClients[#lutClients+1]=client;return client
end}
local vectorKeys={'ColorSaturation','ColorContrast','ColorGamma','ColorGain'}
local scalarKeys={'AutoExposureBias','BloomIntensity','MotionBlurAmount','SceneFringeIntensity','ColorGradingIntensity'}
local function session(originalLUT)
    local pp={ColorGradingLUT=originalLUT or null,WeightedBlendables={Array=array({{Weight=1,Object=object()}})}}
    local original={}
    for i,key in ipairs(vectorKeys)do pp[key]=vec(i+.2);pp['bOverride_'..key]=i%2==0;original[key]=clone(pp[key]);original['bOverride_'..key]=pp['bOverride_'..key]end
    for i,key in ipairs(scalarKeys)do pp[key]=i+.7;pp['bOverride_'..key]=i%2==0;original[key]=pp[key];original['bOverride_'..key]=pp['bOverride_'..key]end
    pp.AutoExposureMethod=0;pp.bOverride_AutoExposureMethod=false
    pp.AutoExposureApplyPhysicalCameraExposure=true;pp.bOverride_AutoExposureApplyPhysicalCameraExposure=true
    pp.AutoExposureBiasCurve=nil;pp.bOverride_AutoExposureBiasCurve=false
    for _,key in ipairs({'AutoExposureMethod','AutoExposureApplyPhysicalCameraExposure','AutoExposureBiasCurve'})do
        original[key]=pp[key];original['bOverride_'..key]=pp['bOverride_'..key]
    end
    for key,value in pairs({LocalExposureMethod=1,LocalExposureHighlightContrastScale=.6,
        LocalExposureShadowContrastScale=.7,LocalExposureDetailStrength=1.3,
        LocalExposureBlurredLuminanceBlend=.6,LocalExposureMiddleGreyBias=1})do
        pp[key]=value;pp['bOverride_'..key]=true;original[key]=value;original['bOverride_'..key]=true
    end
    for _,key in ipairs({'LocalExposureHighlightContrastCurve','LocalExposureShadowContrastCurve'})do
        pp['bOverride_'..key]=false;original['bOverride_'..key]=false
    end
    pp.bOverride_ColorGradingLUT=false
    local component=object({PostProcessSettings=pp,PostProcessBlendWeight=.37})
    local other=object({PostProcessSettings={AutoExposureBias=.75},PostProcessBlendWeight=.9})
    local s={world=world,pawn=object(),camera=object({CameraComponent=component}),
        playerCamera=other,flight={p={x=0,y=0,z=0}},worldExperiments={entries={}}}
    return s,pp,original,component,other
end
local function addActor(s,opts)
    opts=opts or {};local mesh=object({slots={},writes=0});local originals={}
    local sourceMaterials={}
    for slot=0,(opts.slots or 3)-1 do
        originals[slot]=object({BlendMode=0});mesh.slots[slot]=originals[slot]
        sourceMaterials[slot+1]={MaterialInterface=originals[slot]}
    end
    local asset=object({Materials=array(sourceMaterials)})
    function mesh:GetSkinnedAsset()return opts.renderer~='static' and opts.renderer~='groom' and asset or null end
    if opts.renderer=='static' then mesh.StaticMesh=asset end
    if opts.name then function mesh:GetFullName()return opts.name end end
    function mesh:GetNumMaterials()return opts.slots or 3 end
    function mesh:GetMaterial(slot)return self.slots[slot]end
    function mesh:SetMaterial(slot,material)self.writes=self.writes+1;self.slots[slot]=material end
    local actor=opts.actor or object({Mesh=mesh})
    actor.agent=(opts.type or 1)<=2
    function actor:GetWorld()return opts.world or world end
    mesh.owner=actor
    function mesh:GetOwner()return self.owner end
    local entry={actor=actor,type=opts.type or 1,expired=opts.expired,position={X=opts.x or 0,Y=0,Z=0}}
    s.worldExperiments.entries[#s.worldExperiments.entries+1]=entry
    return mesh,originals,entry
end

do
    local path='/ZoneFPVThermal/Thermal/M_PP_ThermalStencilComposite.M_PP_ThermalStencilComposite'
    local base=object()
    loaded[path]=base
    loaded['/Script/Engine.Default__KismetSystemLibrary']=object({GetConsoleVariableIntValue=function(_,name)
        assert(name=='r.CustomDepth');return 3
    end})
    local create=materialLibrary.CreateDynamicMaterialInstance
    local allocations=0
    function materialLibrary:CreateDynamicMaterialInstance(ctx,parent,name,flags)
        assert(ctx==world and parent==base and flags==0)
        allocations=allocations+1
        return object({values={},SetScalarParameterValue=function(self,key,value)self.values[key]=value end,
            K2_GetScalarParameterValue=function(self,key)return self.values[key]end})
    end
    local s,pp,_,camera=session()
    s.compatibleThermal=true;s.reflectedThermalRequested=true
    local coat,coatMaterials,entry=addActor(s,{name='SkeletalMeshComponent /Test.NPC.Coat'})
    local boots,bootMaterials=addActor(s,{name='StaticMeshComponent /Test.NPC.Boots',renderer='static',actor=entry.actor})
    s.worldExperiments.entries[2]=nil
    function entry.actor:K2_GetComponentsByClass()return array({coat,boots})end
    local function stencilSetters(mesh)
        mesh.CustomDepthStencilValue=0;mesh.CustomDepthStencilWriteMask=0;mesh.bRenderCustomDepth=false
        function mesh:SetCustomDepthStencilValue(value)self.CustomDepthStencilValue=value end
        function mesh:SetCustomDepthStencilWriteMask(value)self.CustomDepthStencilWriteMask=value end
        function mesh:SetRenderCustomDepth(value)self.bRenderCustomDepth=value end
    end
    stencilSetters(coat);stencilSetters(boots)
    local rows=pp.WeightedBlendables.Array
    local originalBlendable=rows[1].Object
    assert(vision.apply(s,3) and vision.applied(s,3) and camera.PostProcessBlendWeight==1)
    for step=1,5 do vision.update(s,step/30) end
    assert(coat.bRenderCustomDepth and boots.bRenderCustomDepth,'all visible outfit meshes need stencil')
    boots.bRenderCustomDepth=false
    vision.update(s,2)
    assert(boots.bRenderCustomDepth,'the scheduled audit must repair reset stencil fields')
    assert(coat:GetMaterial(0)==coatMaterials[0] and boots:GetMaterial(0)==bootMaterials[0])
    assert(rows[2].Weight==1 and rows[2].Object.values.ThermalMode==3)
    assert(vision.apply(s,11) and vision.applied(s,11) and allocations==1)
    assert(rows[2].Weight==1 and rows[2].Object.values.ThermalMode==11)
    assert(vision.apply(s,0) and vision.applied(s,0))
    assert(not coat.bRenderCustomDepth and coat.CustomDepthStencilValue==0)
    assert(not boots.bRenderCustomDepth and boots.CustomDepthStencilValue==0)
    assert(#rows==1 and rows[1].Object==originalBlendable and camera.PostProcessBlendWeight==.37)
    materialLibrary.CreateDynamicMaterialInstance=create
    loaded[path]=nil
    loaded['/Script/Engine.Default__KismetSystemLibrary']=nil
    print('PASS reflected thermal compositor tags modular skeletal and static parts, preserves materials, switches palettes and restores the camera')
end
local function verifyOriginal(pp,original)
    for _,key in ipairs(vectorKeys)do
        for _,axis in ipairs({'X','Y','Z','W'})do assert(pp[key][axis]==original[key][axis],key..'.'..axis..' must restore')end
        assert(pp['bOverride_'..key]==original['bOverride_'..key])
    end
    for _,key in ipairs(scalarKeys)do assert(pp[key]==original[key] and pp['bOverride_'..key]==original['bOverride_'..key])end
    for _,key in ipairs({'AutoExposureMethod','AutoExposureApplyPhysicalCameraExposure','AutoExposureBiasCurve'})do
        assert(pp[key]==original[key]and pp['bOverride_'..key]==original['bOverride_'..key],key..' must restore')
    end
    for _,key in ipairs({'LocalExposureMethod','LocalExposureHighlightContrastScale','LocalExposureShadowContrastScale',
        'LocalExposureDetailStrength','LocalExposureBlurredLuminanceBlend','LocalExposureMiddleGreyBias',
        'LocalExposureHighlightContrastCurve','LocalExposureShadowContrastCurve'})do
        assert(pp[key]==original[key]and pp['bOverride_'..key]==original['bOverride_'..key],key..' must restore')
    end
end
local function log(text)logs[#logs+1]=text end
local function finiteSensorRadiance(value)
    -- Check the value actually sent to the material, with three stops of
    -- exposure headroom. This is a numeric HDR bound, not a renderer mock.
    local halfMax=(2-2^-10)*2^15
    assert(type(value)=='number' and value==value and value>0 and value*8<=halfMax,
        'sensor emission must leave finite FP16 exposure headroom')
end

function vision.fixtureSensorColour(material,r,g,b)
    local colour=material.parameters.BaseColorFactor
    assert(colour and colour.R==r and colour.G==g and colour.B==b,
        'opaque Unlit sensor must use the actual expected HDR RGB values')
    return true
end
function vision.fixtureSensorHot(material,fusion)
    local level=vision.TARGET_LEVELS.clothing
    vision.fixtureSensorColour(material,level,fusion and level/16 or level,
        fusion and level/4096 or level)
    assert(material.parameters.BaseColorTexture==loaded[vision.assets.silhouette.white_texture],
        'Unlit sensor must replace outfit-dependent UV sampling with verified opaque white')
    return true
end
function vision.fixtureSensorDark(material)return vision.fixtureSensorColour(material,0,0,0)end

local function run(s,frames,start)
    for frame=1,frames or 5 do vision.update(s,(start or 0)+frame/60)end
end
local function ready(s,mode)
    assert(vision.apply(s,mode,log));run(s,5)
    assert(s.vision and s.vision.activeMode==mode,'requested camera mode must commit')
end
-- Reuse this native surface in the all-accessor deadline regression without
-- rerunning unrelated camera/material cases or maintaining a second mock.
if rawget(_G,'ZONEFPV_VISION_FIXTURE_ONLY')then
    return {vision=vision,steps=defaultWorkSteps,session=session,addActor=addActor,log=log,
        object=object,loaded=loaded,materials=materials,materialLibrary=materialLibrary,world=world,ready=ready,run=run,
        wrapNatives=function(wrap)
            null=wrap(null);world=wrap(world);rendering=wrap(rendering);materialLibrary=wrap(materialLibrary)
            for path,value in pairs(loaded)do loaded[path]=wrap(value)end
            local makeObject,makeArray=object,array
            object=function(fields)return wrap(makeObject(fields))end
            array=function(values)return wrap(makeArray(values))end
        end}
end
local s,pp,original,camera,other=session()
assert(vision.apply(s,6,log))
verifyOriginal(pp,original)
assert(camera.PostProcessBlendWeight==.37 and not s.vision.material,'pending first mode must keep the existing image and materials')
vision.update(s,0)
local activeLUT=lutClients[#lutClients]
assert(pp.ColorGradingLUT==null and pp.ColorGradingIntensity==original.ColorGradingIntensity)
local pendingPinned=false
for i=1,#pp.WeightedBlendables.Array do if pp.WeightedBlendables.Array[i].Object==activeLUT.rt then pendingPinned=true end end
assert(pendingPinned,'pending texture needs a real engine reference without replacing the active LUT')
run(s,3)
assert(pp.ColorGradingIntensity==1 and pp.ColorGradingLUT==activeLUT.rt and s.vision.activeMode==6)
local firstLUT=activeLUT.rt;local firstMaterial=s.vision.material
assert(s.vision.materialSpec==vision.assets.silhouette and vision.assets.silhouette.opaque
    and vision.assets.silhouette.unlit and vision.TARGET_EMISSION==4096)
assert(vision.fixtureSensorHot(firstMaterial))
for _,axis in ipairs({'R','G','B'})do finiteSensorRadiance(firstMaterial.parameters.BaseColorFactor[axis])end
assert(vision.apply(s,4,log));vision.update(s,1)
assert(pp.ColorGradingLUT==firstLUT and s.vision.activeMode==6,'previous complete palette stays visible while the next builds')
run(s,3,1);assert(s.vision.activeMode==4 and pp.ColorGradingLUT~=firstLUT)
local allocations=#lutClients
assert(vision.apply(s,6,log) and s.vision.activeMode==6 and pp.ColorGradingLUT==firstLUT)
assert(#lutClients==allocations and s.vision.material==firstMaterial,'cached mode switch must reuse LUT and material')
assert(other.PostProcessSettings.AutoExposureBias==.75 and other.PostProcessBlendWeight==.9)
vision.restore(s)
assert(not s.vision and activeLUT.destroyed==1 and camera.PostProcessBlendWeight==.37)
assert(pp.ColorGradingLUT==nil and #pp.WeightedBlendables.Array==1);verifyOriginal(pp,original)
print('PASS atomic palette activation, previous image retained, real pending roots and per-flight bounded mode cache')

local unlitParent=loaded[vision.assets.silhouette.path]
unlitParent.alive=false;loaded[vision.assets.silhouette.path]=nil
loaded[vision.assets.uniform_emissive.path]=object({bUsedWithSkeletalMesh=true})
s,pp,original,camera=session();ready(s,6)
assert(s.vision.materialSpec==vision.assets.uniform_emissive)
assert(s.vision.material.parameters.LuminanceFilter.R==1
 and s.vision.material.parameters.LuminanceAmount==vision.TARGET_LEVELS.clothing
 and s.vision.material.parameters.LuminanceFilterMap==loaded[vision.assets.uniform_emissive.white_texture])
vision.restore(s);assert(#pp.WeightedBlendables.Array==1)
loaded[vision.assets.uniform_emissive.path].alive=false;loaded[vision.assets.uniform_emissive.path]=nil
s,pp,original,camera=session();ready(s,6)
assert(s.vision.materialSpec==vision.assets.emissive_fallback)
assert(s.vision.material.parameters.CoilsHeatValue==1
 and s.vision.material.parameters.Korshunov_EmissiveMult==vision.TARGET_LEVELS.clothing)
finiteSensorRadiance(s.vision.material.parameters.Korshunov_EmissiveMult)
vision.restore(s);assert(#pp.WeightedBlendables.Array==1)
unlitParent.alive=true;loaded[vision.assets.silhouette.path]=unlitParent
print('PASS missing primary Unlit asset uses verified Datasmith fallback, then coils only if both prior parents are missing')

s,pp,original,camera=session(object())
local eligible={}
for _=1,40 do local mesh,originals,entry=addActor(s);eligible[#eligible+1]={mesh=mesh,originals=originals,entry=entry}end
local wrongWorld=addActor(s,{world=object()});local far=addActor(s,{x=10001})
local expired=addActor(s,{expired=true});local artifact=addActor(s,{type=3});local player=addActor(s,{actor=s.pawn})
ready(s,6);run(s,65)
assert(#s.vision.meshOrder==40 and s.vision.stats.slots==120)
for _,row in ipairs(eligible)do for _,v in pairs(row.mesh.slots)do assert(v==s.vision.material)end end
assert(wrongWorld.writes==0 and far.writes==0 and expired.writes==0 and artifact.writes==0 and player.writes==0)
local originalTexture=pp.ColorGradingLUT
local foreign=object();eligible[1].mesh.slots[1]=foreign
run(s,40,2)
assert(eligible[1].mesh.slots[1]==s.vision.material and s.vision.stats.reapplied==1,'game appearance replacements must be re-applied')
assert(not vision.apply(s,16,log) and pp.ColorGradingLUT==originalTexture)
ready(s,2)
for _,row in ipairs(eligible)do
 for slot,v in pairs(row.originals)do assert(row.mesh.slots[slot]==(row==eligible[1] and slot==1 and foreign or v))end
end
assert(#s.vision.meshOrder==0,'passive IR restores all target components')
vision.restore(s);assert(#pp.WeightedBlendables.Array==1);verifyOriginal(pp,original)
print('PASS 40 actors, verified slots, world/range/type isolation, appearance changes and passive-mode restoration')

s,pp,original,camera=session()
local body,bodyOriginal,person=addActor(s,{slots=6})
local head,headOriginal,headEntry=addActor(s,{slots=4});headEntry.type=3
head.owner=person.actor
local armour,armourOriginal,armourEntry=addActor(s,{slots=2});armourEntry.type=3
armourEntry.actor.agent=false
local mutant,mutantOriginal,mutantEntry=addActor(s,{type=2,slots=5});mutantEntry.actor.Mesh=nil
-- Hidden body parts become visible later when the appearance/LOD system swaps.
head.bVisible=false;head.bHiddenInGame=true
body.bAffectDynamicIndirectLighting=true
function body:SetAffectDynamicIndirectLighting(value)self.bAffectDynamicIndirectLighting=value end
function person.actor:K2_GetComponentsByClass(class)
 assert(class==loaded['/Script/Engine.MeshComponent'])
 return {body,{type=function()return 'RemoteUnrealParam'end,get=function()return head end},body}
end
function person.actor:GetAttachedActors(out,reset,recursive)assert(reset and recursive);out[1]=armourEntry.actor end
function armourEntry.actor:GetAttachParentActor()return person.actor end
function armourEntry.actor:K2_GetComponentsByClass()return {armour}end
function mutantEntry.actor:K2_GetComponentsByClass()return {mutant}end
ready(s,6);run(s,8)
assert(head.writes==0,'hidden LOD parts must retain their original materials')
head.bVisible=true;head.bHiddenInGame=false;run(s,70,1)
for _,mesh in ipairs({body,head,armour,mutant})do
 for _,v in pairs(mesh.slots)do assert(v==(mesh==mutant and s.vision.surfaceMaterials.skin or s.vision.material))end
end
assert(#s.vision.meshOrder==4 and s.vision.actorCount==2 and body.bAffectDynamicIndirectLighting==false)
local materialCount,clientCount=#materials,#lutClients
for _=1,100 do assert(vision.apply(s,6,log))end
assert(#materials==materialCount and #lutClients==clientCount)
vision.restore(s)
for i,mesh in ipairs({body,head,armour,mutant})do
 for slot,v in pairs(({bodyOriginal,headOriginal,armourOriginal,mutantOriginal})[i])do assert(mesh.slots[slot]==v)end
end
assert(body.bAffectDynamicIndirectLighting==true and #pp.WeightedBlendables.Array==1)
print('PASS modular/attached meshes, newly visible LOD components, reflected wrappers and indirect-light restoration')

s,pp,original,camera=session()
local treeBody,treeOriginal,treeEntry=addActor(s,{slots=2})
local jacket,jacketOriginal,jacketEntry=addActor(s,{slots=3,type=3})
local belt,beltOriginal,beltEntry=addActor(s,{slots=1,type=3})
local forbidden,_,forbiddenEntry=addActor(s,{slots=1,actor=s.pawn})
local root=object();treeEntry.actor.RootComponent=root
treeBody.parent=root;jacket.parent=treeBody;belt.parent=jacket
function root:GetOwner()return treeEntry.actor end
function root:GetWorld()return world end
-- These generated components are attached to the NPC tree but owned by
-- actors omitted from GetAttachedActors and the NPC's owned mesh list.
function treeEntry.actor:K2_GetComponentsByClass()return {treeBody}end
function treeEntry.actor:GetAttachedActors()return {}end
function root:GetNumChildrenComponents()return 1 end
function root:GetChildComponent(index)assert(index==0);return treeBody end
function treeBody:GetNumChildrenComponents()return 2 end
function treeBody:GetChildComponent(index)return ({jacket,forbidden})[index+1]end
function jacket:GetNumChildrenComponents()return 1 end
function jacket:GetChildComponent(index)assert(index==0);return {type=function()return 'RemoteUnrealParam'end,get=function()return belt end}end
function belt:GetNumChildrenComponents()return 1 end
function belt:GetChildComponent(index)assert(index==0);return treeBody end -- malformed cycle stays bounded
function jacket:GetOwner()return jacketEntry.actor end
function belt:GetOwner()return beltEntry.actor end
function jacketEntry.actor:GetAttachParentActor()return treeEntry.actor end
function beltEntry.actor:GetAttachParentActor()return jacketEntry.actor end
function forbidden:GetOwner()return s.pawn end
ready(s,6)
for _,mesh in ipairs({treeBody,jacket,belt})do for _,material in pairs(mesh.slots)do assert(material==s.vision.material)end end
assert(forbidden.writes==0 and #s.vision.meshOrder==3 and s.vision.stats.attachments==2)
local treeMIDs=#materials
run(s,120,1);assert(#materials==treeMIDs and s.vision.stats.attachments==2)
vision.restore(s)
for i,mesh in ipairs({treeBody,jacket,belt})do
 for slot,material in pairs(({treeOriginal,jacketOriginal,beltOriginal})[i])do assert(mesh.slots[slot]==material)end
end
assert(#pp.WeightedBlendables.Array==1)
print('PASS bounded zero-based component attachment tree, separate clothing owners, cycles and player exclusion')

s,pp,original,camera=session()
local growing,growingOriginal=addActor(s,{slots=1})
local slotCount=1
function growing:GetNumMaterials()return slotCount end
ready(s,6)
local late=object();slotCount=3;growing.slots[1]=late;growing.slots[2]=null
growing:GetSkinnedAsset().Materials[2]={MaterialInterface=late}
growing:GetSkinnedAsset().Materials[3]={MaterialInterface=object({BlendMode=0})}
run(s,20,1)
assert(growing.slots[0]==s.vision.material and growing.slots[1]==s.vision.material and growing.slots[2]==s.vision.material)
assert(s.vision.stats.lateSlots==2 and s.vision.stats.nullSlots==1 and s.vision.stats.slots==3)
local lateMaterials=#materials
run(s,120,2);assert(#materials==lateMaterials and s.vision.stats.lateSlots==2)
-- A genuine null material update must be re-applied and restored as null.
growing.slots[0]=nil;run(s,20,5)
assert(growing.slots[0]==s.vision.material)
-- Failure to read a slot must not replace its retained original with null.
local getGrowing=growing.GetMaterial
function growing:GetMaterial(slot)if slot==1 then error('streaming read failure')end;return getGrowing(self,slot)end
run(s,20,6)
growing.GetMaterial=getGrowing
vision.restore(s)
assert(growing.slots[0]==nil and growing.slots[1]==late and growing.slots[2]==nil)
assert(#pp.WeightedBlendables.Array==1)
print('PASS late outfit slots, null/default materials, failed native reads and exact null restoration without MID growth')

s,pp,original,camera=session()
local physical,physicalOriginal=addActor(s,{slots=4})
physical.slots[1].BlendMode=1 -- a real masked outfit must still be hot
physical.slots[2].BlendMode=2 -- optical shell/card must retain transparency
physical.slots[3]=null
physical:GetSkinnedAsset().Materials[4].MaterialInterface.BlendMode=1
local weapon,weaponOriginal=addActor(s,{renderer='static',name='NPC:CharacterMesh0:WeaponInHandsMesh:WeaponAttachmentSM_wpn_obrez_SM_pin'})
weapon.slots[0]=null
local hair,hairOriginal=addActor(s,{renderer='groom',name='NPC:SK_fac_30_25:GroomComponent'})
local arrow,arrowOriginal=addActor(s,{renderer='static',name='NPC:LookAtDirectionArrow'})
local shadow,shadowOriginal=addActor(s,{name='NPC:ShadowBody'});shadow.bRenderInMainPass=false
ready(s,6)
assert(physical.slots[0]==s.vision.material and physical.slots[1]==s.vision.material)
assert(physical.slots[2]==physicalOriginal[2] and physical.slots[3]==null)
for _,mesh in ipairs({weapon,hair,arrow,shadow})do assert(mesh.writes==0)end
assert(s.vision.stats.slots==2 and s.vision.stats.nullSlots==0 and s.vision.targetMIDCount==0)
-- A disappearing surface remains empty; a later genuine opaque material
-- becomes eligible again without replacing the rest of the outfit.
physical.slots[0]=null;physical:GetSkinnedAsset().Materials[1].MaterialInterface=object({BlendMode=1})
run(s,20,1);assert(physical.slots[0]==null)
local rebuilt=object({BlendMode=0});physical.slots[0]=rebuilt
run(s,20,2);assert(physical.slots[0]==s.vision.material)
physical.bHiddenInGame=true;run(s,20,3)
assert(physical.slots[0]==rebuilt and physical.slots[1]==physicalOriginal[1] and #s.vision.meshOrder==0)
physical.bHiddenInGame=false;run(s,70,4)
assert(physical.slots[0]==s.vision.material and physical.slots[1]==s.vision.material)
vision.restore(s)
assert(physical.slots[0]==rebuilt and physical.slots[1]==physicalOriginal[1] and physical.slots[3]==null)
assert(#pp.WeightedBlendables.Array==1)
print('PASS physical body/masked clothing, helper/weapon/groom/optical exclusions, empty sections and visibility changes')

s,pp,original,camera=session()
local beamBody,beamBodyOriginal,beamPerson=addActor(s)
local actualBeam,actualBeamOriginal=addActor(s,{type=3,slots=1,renderer='static',name='NPC:AdditionalMesh_001'})
local materialBeam,materialBeamOriginal=addActor(s,{type=3,slots=1,renderer='static',name='NPC:AdditionalMesh_002'})
materialBeam.slots[0].BlendMode=1
materialBeam.slots[0].GetFullName=function()return '/Game/_Stalker_2/VFX/Environment/light/M_FakeFlashLight_Mesh' end
local flashlight=object({FakeLightBeamComponent=actualBeam})
local flashlightClass=object();loaded['/Script/Stalker2.FlashlightComponent']=flashlightClass
function flashlightClass:IsAnyClass()return true end
function flashlightClass:GetFullName()return 'Class /Script/Stalker2.FlashlightComponent'end
function beamPerson.actor:K2_GetComponentsByClass(class)
 if class==flashlightClass then return {flashlight}end
 assert(class==loaded['/Script/Engine.MeshComponent']);return {beamBody,actualBeam,materialBeam}
end
ready(s,6)
assert(actualBeam.writes==0 and materialBeam.writes==0 and s.vision.beamMeshes[actualBeam:GetAddress()]==actualBeam)
for _,material in pairs(beamBody.slots)do assert(material==s.vision.material)end
run(s,120,1);assert(actualBeam.writes==0 and materialBeam.writes==0 and s.vision.targetMIDCount==0)
vision.restore(s)
for slot,material in pairs(beamBodyOriginal)do assert(beamBody.slots[slot]==material)end
assert(actualBeam.slots[0]==actualBeamOriginal[0] and materialBeam.slots[0]==materialBeamOriginal[0])
assert(#pp.WeightedBlendables.Array==1)
print('PASS exact FlashlightComponent beam role and cooked masked flashlight material stay unchanged')

s,pp,original,camera=session()
local overlayMesh,overlayOriginal=addActor(s,{slots=2})
local overlay=object();overlayMesh.overlay=overlay
function overlayMesh:GetOverlayMaterial()return self.overlay or null end
function overlayMesh:SetOverlayMaterial(material)self.overlay=material end
ready(s,6)
assert(overlayMesh.overlay==nil and s.vision.stats.overlays==1)
local newOverlay=object();overlayMesh.overlay=newOverlay;run(s,20,1)
assert(overlayMesh.overlay==nil and s.vision.stats.overlays==1)
ready(s,9);assert(overlayMesh.overlay==nil)
ready(s,2)
assert(overlayMesh.overlay==newOverlay,'restore the newest real overlay after appearance changes')
for slot,material in pairs(overlayOriginal)do assert(overlayMesh.slots[slot]==material)end
vision.restore(s);assert(#pp.WeightedBlendables.Array==1)

s,pp,original,camera=session()
local rejectedOverlay,rejectedOriginal=addActor(s,{slots=2})
rejectedOverlay.overlay=overlay
function rejectedOverlay:GetOverlayMaterial()return self.overlay end
function rejectedOverlay:SetOverlayMaterial()end
ready(s,6)
assert(#s.vision.meshOrder==0 and s.vision.stats.rejected==1 and rejectedOverlay.overlay==overlay)
for slot,material in pairs(rejectedOriginal)do assert(rejectedOverlay.slots[slot]==material)end
vision.restore(s);assert(#pp.WeightedBlendables.Array==1)
print('PASS overlay readback, appearance updates, thermal/passive restoration and rejected-write rollback')

s,pp,original,camera=session()
local reject,originals=addActor(s,{slots=4})
local normalSet=reject.SetMaterial
function reject:SetMaterial(slot,value)
 if slot==2 and self.reject~=false then return end
 normalSet(self,slot,value)
end
ready(s,3)
assert(#s.vision.meshOrder==0 and s.vision.stats.rejected==1,'silent SetMaterial failure must not count as an applied component')
for slot,v in pairs(originals)do assert(reject.slots[slot]==v,'rejected component rolls back every changed slot')end
reject.reject=false;run(s,5,6)
assert(#s.vision.meshOrder==1 and reject.slots[2]==s.vision.material,'a rejected component must be retried')
vision.restore(s)
assert(#pp.WeightedBlendables.Array==1)
print('PASS rejected native writes, GetMaterial readback, atomic rollback and retry')

s,pp,original,camera=session()
local wrapped,wrappedOriginal=addActor(s,{slots=4})
local wrappedSet=wrapped.SetMaterial
function wrapped:SetMaterial(slot,material)
 if s.vision and material==s.vision.material then
  self.slots[slot]=object({Parent=material})
 else wrappedSet(self,slot,material)end
end
ready(s,6)
assert(#s.vision.meshOrder==1 and s.vision.stats.rejected==0 and s.vision.targetMIDCount==0)
run(s,80,1)
assert(s.vision.stats.reapplied==0,'inherited sensor material must not be overwritten on each audit')
vision.restore(s)
for slot,v in pairs(wrappedOriginal)do assert(wrapped.slots[slot]==v)end
assert(#pp.WeightedBlendables.Array==1)
print('PASS verified component-local descendants are accepted and their original slots restored')

s,pp,original,camera=session()
local owned,ownedOriginal=addActor(s,{slots=4})
local ownedSet=owned.SetMaterial;local created=0
function owned:SetMaterial(slot,material)
 if s.vision and material==s.vision.material then return end
 ownedSet(self,slot,material)
end
function owned:CreateDynamicMaterialInstance(slot,parent,name)
 assert(parent==loaded[vision.assets.silhouette.path],'native fallback must use the cooked Unlit parent, not another MID')
 created=created+1
 local mid=materialLibrary:CreateDynamicMaterialInstance(world,parent,name,0)
 self.slots[slot]=mid;return mid
end
ready(s,6)
assert(#s.vision.meshOrder==1 and created==4 and s.vision.stats.localMIDs==4)
for _,material in pairs(owned.slots)do
 assert(vision.fixtureSensorHot(material))
 for _,axis in ipairs({'R','G','B'})do finiteSensorRadiance(material.parameters.BaseColorFactor[axis])end
end
run(s,120,1);assert(created==4,'verified local MIDs must be retained without allocating during maintenance')
ready(s,9)
for _,material in pairs(owned.slots)do assert(vision.fixtureSensorHot(material,true),'local MIDs must retain the verified Fusion RGB')end
local cachedVision=s.vision
local ownedMIDs={};for _,material in pairs(owned.slots)do ownedMIDs[#ownedMIDs+1]=material end
for cycle=1,10 do
 ready(s,2)
 for slot,v in pairs(ownedOriginal)do assert(owned.slots[slot]==v)end
 ready(s,6)
 for _,material in pairs(owned.slots)do assert(vision.fixtureSensorHot(material))end
 assert(created==4 and s.vision.targetMIDCount==4,'passive/thermal switches must reuse verified local MIDs')
end
vision.restore(s)
for slot,v in pairs(ownedOriginal)do assert(owned.slots[slot]==v)end
assert(#pp.WeightedBlendables.Array==1 and not next(cachedVision.cachedMIDs) and not next(cachedVision.cachedMaterialIds))
for _,material in ipairs(ownedMIDs)do assert(not cachedVision.pins[material:GetAddress()],'cached MID pin must be released at final restore')end
print('PASS component-owned native MID fallback, exact parameters, passive/thermal cache reuse and complete reference cleanup')

s,pp,original,camera=session()
local failing=addActor(s,{slots=1});local attempts=0
function failing:SetMaterial()end
function failing:CreateDynamicMaterialInstance()attempts=attempts+1;return null end
ready(s,6);run(s,120,1)
assert(attempts==1 and s.vision.stats.rejected==1,'failed components must back off instead of rebuilding every scan')
for cycle=1,20 do run(s,70,cycle*6)end
assert(attempts==1 and s.vision.targetMIDCount==1 and s.vision.pinCount==2)
vision.restore(s);assert(#pp.WeightedBlendables.Array==1)
print('PASS failed component fallback attempts and rejection records remain bounded across repeated scans')

s,pp,original,camera=session()
local badFallback,badFallbackOriginal=addActor(s,{slots=1})
local setBadFallback=badFallback.SetMaterial;local badAttempts=0;local badMID
function badFallback:SetMaterial(slot,material)
 if s.vision and material==s.vision.material then return end
 setBadFallback(self,slot,material)
end
function badFallback:CreateDynamicMaterialInstance(slot,parent,name)
 badAttempts=badAttempts+1;badMID=materialLibrary:CreateDynamicMaterialInstance(world,parent,name,0)
 function badMID:K2_GetVectorParameterValue()return {R=0,G=0,B=0,A=1}end
 self.slots[slot]=badMID;return badMID
end
ready(s,6)
assert(badFallback.slots[0]==badFallbackOriginal[0] and badAttempts==1 and s.vision.targetMIDCount==1)
assert(not next(s.vision.localMaterials) and not next(s.vision.cachedMIDs) and not s.vision.pins[badMID:GetAddress()])
for cycle=1,10 do run(s,70,cycle*6)end
assert(badAttempts==1 and badFallback.slots[0]==badFallbackOriginal[0])
vision.restore(s);assert(#pp.WeightedBlendables.Array==1)
print('PASS failed assigned MID parameters roll back immediately, release pins and never repeat allocation')


s,pp,original,camera=session()
ready(s,3)
local previous={}
for wave=1,20 do
 for _,row in ipairs(previous)do row.entry.expired=true end
 local fresh={}
 for _=1,7 do local mesh,originals,entry=addActor(s);fresh[#fresh+1]={mesh=mesh,originals=originals,entry=entry}end
 run(s,70,wave*2)
 for _,row in ipairs(fresh)do assert(row.mesh.slots[0]==s.vision.material)end
 for _,row in ipairs(previous)do assert(row.mesh.slots[0]==row.originals[0])end
 assert(s.vision.pinCount==23 and #pp.WeightedBlendables.Array<=65,'original materials must release/reuse engine reference slots')
 previous=fresh
end
vision.restore(s);assert(#pp.WeightedBlendables.Array==1);verifyOriginal(pp,original)
print('PASS streamed actor churn retains bounded material references and releases originals')

s,pp,original,camera=session()
local farthest
for i=1,vision.MAX_ACTORS do farthest=addActor(s,{slots=1,x=5000+i*10})end
ready(s,3);run(s,vision.MAX_ACTORS)
local closeTarget=addActor(s,{slots=1,x=50});run(s,20,3)
assert(s.vision.actorCount==vision.MAX_ACTORS and closeTarget.slots[0]==s.vision.material and farthest.slots[0]~=s.vision.material)
s.world=object();vision.update(s,4);assert(not s.vision and #pp.WeightedBlendables.Array==1)
print('PASS nearest target priority, hard actor bound and world lifecycle cleanup')

s,pp,original,camera=session()
assert(vision.apply(s,5,log));local failed=lutClients[#lutClients];failed.failure=true
run(s,3)
assert(s.vision.lutFailed and failed.updates==1 and not s.vision.activeMode)
verifyOriginal(pp,original);vision.restore(s);assert(failed.destroyed==1)
s,pp,original,camera=session();local fusion=addActor(s)
assert(vision.apply(s,9,log));vision.update(s,0)
assert(s.vision.activeMode==9 and not s.vision.lut and pp.ColorSaturation.X==1 and fusion.slots[0]==s.vision.material)
vision.restore(s);verifyOriginal(pp,original)
print('PASS failed palette preserves original image; Fusion commits immediately with RGB scenery')

-- Parameter readback is part of activation: a silent unsupported parameter
-- must never be reported as a working thermal material.
s,pp,original,camera=session()
local createMID=materialLibrary.CreateDynamicMaterialInstance
function materialLibrary:CreateDynamicMaterialInstance(...)
 local mid=createMID(self,...)
 function mid:K2_GetVectorParameterValue()return {R=0,G=0,B=0,A=1}end
 return mid
end
assert(vision.apply(s,6,log));run(s,5)
assert(not s.vision,'failed material activation must restore the entire sensor transaction')
verifyOriginal(pp,original);vision.restore(s)
materialLibrary.CreateDynamicMaterialInstance=createMID
assert(#pp.WeightedBlendables.Array==1)
print('PASS unsupported primary Unlit HDR RGB parameter cannot silently activate thermal rendering')

local lamps={}
loaded['/Script/Engine.SpotLight']=object()
local gameplay=object();loaded['/Script/Engine.Default__GameplayStatics']=gameplay
function gameplay:BeginDeferredActorSpawnFromClass(context,class,transform,collision,owner,scale)
 assert(class==loaded['/Script/Engine.SpotLight'] and context==owner and collision==1 and scale==0)
 local light=object({values={}})
 for _,method in ipairs({'SetMobility','SetIntensity','SetAttenuationRadius','SetInnerConeAngle','SetOuterConeAngle','SetCastShadows'})do
  light[method]=function(self,value)self.values[method]=value end
 end
 local actor=object({SpotLightComponent=light})
 function actor:SetActorEnableCollision(value)assert(value==false)end
 function actor:K2_AttachToActor(parent,socket,l,r,sc,weld)
  assert(parent==owner and l==2 and r==2 and sc==2 and weld==false);self.attached=parent;return true
 end
 function actor:K2_DestroyActor()self.destroyed=true;self.alive=false end
 lamps[#lamps+1]=actor;return actor
end
function gameplay:FinishSpawningActor(actor,transform,scale)assert(scale==0);actor.finished=true end
s,pp,original,camera=session()
function s.camera:GetTransform()return {Translation={X=0,Y=0,Z=0},Rotation={X=0,Y=0,Z=0,W=1},Scale3D={X=1,Y=1,Z=1}}end
assert(vision.apply(s,12,log) and #lamps==0,'IR lamp must not appear before its camera profile is ready')
run(s,5)
local lamp=lamps[#lamps]
assert(lamp and lamp.finished and lamp.attached==s.camera and lamp.SpotLightComponent.values.SetAttenuationRadius==3500)
assert(not s.vision.material and vision.apply(s,12,log) and #lamps==1)
ready(s,2);assert(lamp.destroyed,'IR lamp must switch off when another mode commits')
vision.restore(s);assert(#pp.WeightedBlendables.Array==1)
print('PASS IR LED atomically starts with its profile, stays camera-attached and is destroyed on mode change')

s,pp,original,camera=session()
local capMesh,capOriginal=addActor(s,{slots=4})
local pinLimit=vision.MAX_PINS;vision.MAX_PINS=4
ready(s,3)
assert(capMesh.writes==0 and #s.vision.meshOrder==0,'reference budget failure must leave the entire component untouched')
vision.MAX_PINS=pinLimit;run(s,5,2)
assert(capMesh.slots[0]==s.vision.material)
vision.restore(s);for slot,v in pairs(capOriginal)do assert(capMesh.slots[slot]==v)end
assert(#pp.WeightedBlendables.Array==1)
print('PASS entire component pin-budget rollback and retry')

s,pp,original,camera=session();pp.ColorGamma=nil
assert(vision.apply(s,3,log));run(s,5)
assert(not s.vision and camera.PostProcessBlendWeight==.37 and #pp.WeightedBlendables.Array==1)
assert(pp.ColorSaturation.X==original.ColorSaturation.X and pp.ColorContrast.X==original.ColorContrast.X)
print('PASS interrupted profile activation restores camera and all engine references')

local rawOpen=io.open;local saved;local mode='ok'
io.open=function(path,openMode)
 assert(path=='mock/vision-settings.txt')
 if mode=='openFail' or (openMode=='r' and saved==nil)then return nil end
 return {read=function()return saved end,write=function(_,text)if mode=='writeFail'then return nil end;saved=text;return true end,
 close=function()if mode=='closeFail'then return nil end;return true end}
end
assert(settings.load('mock/')==0)
for value=0,15 do assert(settings.save('mock/',tostring(value)));assert(settings.load('mock/')==((value==2 or value==10 or value==12)and 1 or value==15 and 3 or value))end
for _,bad in ipairs({'16','-1','1.0','2 injected','999999999999999999','','01'})do assert(not settings.save('mock/',bad) and settings.parse(bad)==nil)end
for _,failure in ipairs({'openFail','writeFail','closeFail'})do mode=failure;assert(not settings.save('mock/','5'))end
io.open=rawOpen
print('PASS strict sensor preferences and file failure handling')

-- Secondary mesh passes belong only to successfully captured physical targets.
local function secondaryMesh(state,depth,decals,opts)
 local mesh,originals,entry=addActor(state,opts)
 mesh.bRenderCustomDepth=depth;mesh.bReceivesDecals=decals;mesh.CustomDepthStencilValue=73
 mesh.depthWrites=0;mesh.decalWrites=0
 function mesh:SetRenderCustomDepth(value)self.depthWrites=self.depthWrites+1;self.bRenderCustomDepth=value end
 function mesh:SetReceivesDecals(value)self.decalWrites=self.decalWrites+1;self.bReceivesDecals=value end
 return mesh,originals,entry
end
for _,depth in ipairs({false,true})do for _,decals in ipairs({false,true})do
 s,pp=session()
 local mesh,originals=secondaryMesh(s,depth,decals)
 ready(s,3);run(s,90,1)
 assert(mesh.bRenderCustomDepth==false and mesh.bReceivesDecals==false and mesh.CustomDepthStencilValue==73)
 assert(mesh.depthWrites==(depth and 1 or 0) and mesh.decalWrites==(decals and 1 or 0),'held flags must not rebuild render state every audit')
 ready(s,2)
 assert(mesh.bRenderCustomDepth==depth and mesh.bReceivesDecals==decals)
 assert(mesh.depthWrites==(depth and 2 or 0) and mesh.decalWrites==(decals and 2 or 0))
 for slot,material in pairs(originals)do assert(mesh.slots[slot]==material)end
 vision.restore(s)
end end
s,pp=session()
local reenabled,_,reenabledEntry=secondaryMesh(s,false,false)
ready(s,3)
reenabled.bRenderCustomDepth=true;reenabled.bReceivesDecals=true;run(s,30,1)
assert(not reenabled.bRenderCustomDepth and not reenabled.bReceivesDecals)
assert(reenabled.depthWrites==1 and reenabled.decalWrites==1)
reenabledEntry.position.X=10001;run(s,8,2)
assert(reenabled.bRenderCustomDepth and reenabled.bReceivesDecals,'range exit restores game re-enables observed after initial false')
assert(reenabled.depthWrites==2 and reenabled.decalWrites==2)
vision.restore(s)

s,pp=session()
local foreign=secondaryMesh(s,true,true);ready(s,3)
foreign.bRenderCustomDepth=true;foreign.bReceivesDecals=true
vision.restore(s)
assert(foreign.bRenderCustomDepth and foreign.bReceivesDecals and foreign.depthWrites==1 and foreign.decalWrites==1,
 'teardown must preserve an already restored external state without redundant writes')

s,pp=session()
local rejected=secondaryMesh(s,true,true)
function rejected:SetMaterial()end
ready(s,3);run(s,20,1)
assert(#s.vision.meshOrder==0 and rejected.depthWrites==0 and rejected.decalWrites==0)
assert(rejected.bRenderCustomDepth and rejected.bReceivesDecals,'failed thermal capture must never own secondary passes')
vision.restore(s)

s,pp=session()
local missing=secondaryMesh(s,true,true);missing.SetRenderCustomDepth=nil
local refused=secondaryMesh(s,true,true)
function refused:SetRenderCustomDepth()self.depthWrites=self.depthWrites+1 end
local partial=secondaryMesh(s,true,true)
function partial:SetRenderCustomDepth(value)
 self.depthWrites=self.depthWrites+1;self.bRenderCustomDepth=value
 if value==false then error('fixture exception after native mutation')end
end
ready(s,3);run(s,90,1)
assert(#s.vision.meshOrder==3 and s.vision.stats.rejected==0,'unsupported secondary passes must retain full thermal material coverage')
assert(missing.bRenderCustomDepth and refused.bRenderCustomDepth and not partial.bRenderCustomDepth)
assert(missing.depthWrites==0 and refused.depthWrites==1 and partial.depthWrites==1,'unavailable/rejected setters must not retry every frame')
assert(not missing.bReceivesDecals and not refused.bReceivesDecals and not partial.bReceivesDecals)
refused.bRenderCustomDepth=false -- another system changes a rejected flag later
vision.restore(s)
assert(missing.bRenderCustomDepth and not refused.bRenderCustomDepth and partial.bRenderCustomDepth,
 'a rejected setter never owns a later external flag change')
assert(missing.bReceivesDecals and refused.bReceivesDecals and partial.bReceivesDecals)
assert(refused.depthWrites==1 and partial.depthWrites==2,'partial setter exceptions must retain restoration ownership')
print('PASS scoped thermal CustomDepth/decals: exact flag restoration, latest re-enable, no-op avoidance, range exit, rejected capture and partial-write failures')


-- Retain parameter/coverage regressions for the Datasmith fallback. It may
-- only be selected while the verified primary Unlit parent is unavailable.
unlitParent.alive=false;loaded[vision.assets.silhouette.path]=nil
loaded[vision.assets.uniform_emissive.path]=object({bUsedWithSkeletalMesh=true})
s,pp,original,camera=session()
local uniform,uniformOriginal=addActor(s,{slots=3})
uniformOriginal[1].BlendMode=1 -- Genuine masked clothing remains a hot surface.
ready(s,3)
assert(s.vision.materialSpec==vision.assets.uniform_emissive)
local sensor=s.vision.material
assert(sensor.parameters.LuminanceAmount==vision.TARGET_LEVELS.clothing)
assert(sensor.parameters.LuminanceFilterMap==loaded[vision.assets.uniform_emissive.white_texture])
for _,axis in ipairs({'R','G','B'})do
 assert(sensor.parameters.LuminanceFilter[axis]==1,'white hot must use a unit-white filter rather than squared HDR emission')
 finiteSensorRadiance(sensor.parameters.LuminanceFilter[axis]*sensor.parameters.LuminanceAmount)
end
for slot=0,2 do assert(uniform.slots[slot]==sensor)end
vision.restore(s);verifyOriginal(pp,original)
for slot,value in pairs(uniformOriginal)do assert(uniform.slots[slot]==value)end
assert(#pp.WeightedBlendables.Array==1)
print('PASS uniform white emissive filter covers opaque/masked clothing with bounded radiance and complete restoration')

s,pp,original,camera=session()
local localUniform,localOriginal=addActor(s,{slots=2})
local localSet=localUniform.SetMaterial;local newUniformMIDs=0
function localUniform:SetMaterial(slot,material)
 if s.vision and material==s.vision.material then return end
 localSet(self,slot,material)
end
function localUniform:CreateDynamicMaterialInstance(slot,parent,name)
 assert(parent==loaded[vision.assets.uniform_emissive.path])
 newUniformMIDs=newUniformMIDs+1
 local mid=materialLibrary:CreateDynamicMaterialInstance(world,parent,name,0)
 self.slots[slot]=mid;return mid
end
ready(s,3)
assert(newUniformMIDs==2 and s.vision.stats.rejected==0)
for _,material in pairs(localUniform.slots)do
 assert(material.parameters.LuminanceFilter.R==1 and material.parameters.LuminanceFilter.G==1 and material.parameters.LuminanceFilter.B==1)
 assert(material.parameters.LuminanceAmount==vision.TARGET_LEVELS.clothing and material.parameters.LuminanceFilterMap==loaded[vision.assets.uniform_emissive.white_texture])
end
ready(s,9)
for _,material in pairs(localUniform.slots)do
 assert(material.parameters.LuminanceFilter.R==1 and material.parameters.LuminanceFilter.G==256/vision.TARGET_EMISSION and material.parameters.LuminanceFilter.B==1/vision.TARGET_EMISSION)
 assert(material.parameters.LuminanceAmount==vision.TARGET_LEVELS.clothing)
end
ready(s,2);for slot,value in pairs(localOriginal)do assert(localUniform.slots[slot]==value)end
ready(s,3);assert(newUniformMIDs==2)
for _,material in pairs(localUniform.slots)do assert(material.parameters.LuminanceFilter.G==1 and material.parameters.LuminanceAmount==vision.TARGET_LEVELS.clothing)end
vision.restore(s);assert(#pp.WeightedBlendables.Array==1)
print('PASS component-owned uniform emitter copies texture/RGB/luminance, updates Fusion and reuses bounded cached MIDs')
unlitParent.alive=true;loaded[vision.assets.silhouette.path]=unlitParent

vision.clearPrewarm()
local hostSession,hostPP,hostOriginal,hostCamera=session()
local warmContext={world=world,camera=hostCamera}
local warmClients=#lutClients
local warmed,state=vision.prewarm(warmContext,3,log)
assert(warmed==false and state=='pending' and #lutClients==warmClients+1)
local warmClient=lutClients[#lutClients];local warmTexture=warmClient.rt
assert(#hostPP.WeightedBlendables.Array==2 and hostPP.WeightedBlendables.Array[2].Object==warmTexture)
assert(hostPP.WeightedBlendables.Array[2].Weight==0 and hostPP.ColorGradingLUT==null and hostCamera.PostProcessBlendWeight==.37)
verifyOriginal(hostPP,hostOriginal)
assert(vision.prewarm(warmContext,3,log)==false and warmClient.updates==2)
assert(vision.prewarm(warmContext,3,log)==true and warmClient.updates==3)
for _=1,20 do assert(vision.prewarm(warmContext,3,log)==true)end
assert(warmClient.updates==3 and #lutClients==warmClients+1 and #hostPP.WeightedBlendables.Array==2)
verifyOriginal(hostPP,hostOriginal)

s,pp,original,camera=session()
assert(vision.apply(s,3,log) and s.vision.activeMode==3 and pp.ColorGradingLUT==warmTexture)
assert(not s.vision.pending and s.vision.lut==nil and warmClient.updates==3,'first apply uses prepared texture before any vision.update')
vision.restore(s)
assert(warmClient.destroyed==0 and #hostPP.WeightedBlendables.Array==2)
s,pp,original,camera=session()
assert(vision.apply(s,3,log) and s.vision.activeMode==3 and pp.ColorGradingLUT==warmTexture)
ready(s,4)
local flightClient=lutClients[#lutClients]
assert(flightClient~=warmClient,'later mode changes own a separate per-flight client')
vision.restore(s)
assert(flightClient.destroyed==1 and warmClient.destroyed==0)
s,pp,original,camera=session();assert(vision.apply(s,3,log))
vision.clearPrewarm()
assert(warmClient.destroyed==1 and #hostPP.WeightedBlendables.Array==1)
assert(pp.ColorGradingLUT==warmTexture and s.vision.lutPins[3]==warmTexture,'FPV owns the adopted texture independently')
vision.restore(s);verifyOriginal(hostPP,hostOriginal)

assert(vision.prewarm(warmContext,3,log)==false)
local replacedClient=lutClients[#lutClients]
assert(vision.prewarm(warmContext,4,log)==false and replacedClient.destroyed==1 and #hostPP.WeightedBlendables.Array==2)
local damagedClient=lutClients[#lutClients];damagedClient.rt.alive=false
assert(vision.prewarm(warmContext,4,log)==false and damagedClient.destroyed==1)
assert(#hostPP.WeightedBlendables.Array==2,'an invalid RT must not accumulate stale host references')
local failedClient=lutClients[#lutClients];failedClient.failure=true
local failed,why=vision.prewarm(warmContext,4,log)
assert(failed==nil and why:find('test LUT failure') and failedClient.destroyed==1 and #hostPP.WeightedBlendables.Array==1)
local failedCount=#lutClients
for _=1,20 do assert(vision.prewarm(warmContext,4,log)==nil)end
assert(#lutClients==failedCount,'same-scope draw failures must not allocate/retry on every idle frame')
vision.clearPrewarm()

assert(vision.prewarm(warmContext,3,log)==false)
local oldHostClient=lutClients[#lutClients]
local secondHostSession,secondHostPP,_,secondHostCamera=session()
local secondContext={world=world,camera=secondHostCamera}
assert(vision.prewarm(secondContext,3,log)==false and oldHostClient.destroyed==1)
assert(#hostPP.WeightedBlendables.Array==1 and #secondHostPP.WeightedBlendables.Array==2)
local oldWorld,oldWorldClient=world,lutClients[#lutClients]
world=object();secondContext.world=world
assert(vision.prewarm(secondContext,3,log)==false and oldWorldClient.destroyed==1 and #secondHostPP.WeightedBlendables.Array==2)
local deadWorldClient=lutClients[#lutClients];world.alive=false
assert(vision.prewarm(secondContext,3,log)==nil and deadWorldClient.destroyed==1 and #secondHostPP.WeightedBlendables.Array==1)
world=oldWorld
for _,offMode in ipairs({0,9,16})do
 assert(vision.prewarm(warmContext,3,log)==false)
 local disabledClient=lutClients[#lutClients]
 local result,detail=vision.prewarm(warmContext,offMode,log)
 assert((offMode==16 and result==nil)or(result==true and detail=='ready'))
 assert(disabledClient.destroyed==1 and #hostPP.WeightedBlendables.Array==1)
end
assert(vision.prewarm(warmContext,3,log)==false)
local deadHostClient=lutClients[#lutClients];hostCamera.alive=false
assert(vision.prewarm(warmContext,3,log)==nil and deadHostClient.destroyed==1)
vision.clearPrewarm()
print('PASS selected-mode prewarm: invisible pending roots, bounded work/cache, first-apply commit, independent FPV ownership, mode/world/host invalidation and failure cleanup')

-- A sensor forces camera blend weight back to one. Disabling only that weight
-- used to make the sensor revive the preceding analog grain and vignette.
local analog=dofile('mod/Scripts/analog.lua')
local analogScalars={'FilmGrainIntensity','FilmGrainTexelSize','FilmGrainIntensityShadows',
 'FilmGrainIntensityMidtones','FilmGrainIntensityHighlights','VignetteIntensity'}
for mode=0,vision.modes.max do
    for style=1,4 do
        s,pp,original,camera=session()
        local state={}
        for i,key in ipairs(analogScalars)do pp[key]=i/20;pp['bOverride_'..key]=false end
        analog.apply(camera,true,style,state)
        assert(vision.apply(s,mode,log));run(s,5)
        if mode>0 then assert(s.vision.activeMode==mode)end
        vision.restore(s)
        analog.apply(camera,false,0,state)
        assert(vision.apply(s,mode,log));run(s,5)
        for i,key in ipairs(analogScalars)do
            assert(pp[key]==i/20 and not pp['bOverride_'..key],
                ('analog off must not return under vision %d, style %d, field %s'):format(mode,style,key))
        end
        -- Switching a sensor with analog unchanged must keep analog disabled.
        local nextMode=(mode+1)%(vision.modes.max+1)
        assert(vision.apply(s,nextMode,log));run(s,5)
        for _,key in ipairs(analogScalars)do assert(not pp['bOverride_'..key])end
        assert(vision.apply(s,0,log))
        assert(camera.PostProcessBlendWeight==.37)
        verifyOriginal(pp,original)
        -- Enabling again must capture a fresh clean baseline, not its old style.
        analog.apply(camera,true,style,state)
        assert(vision.apply(s,nextMode,log));run(s,5)
        vision.restore(s);analog.apply(camera,false,0,state)
        verifyOriginal(pp,original)
        for i,key in ipairs(analogScalars)do assert(pp[key]==i/20 and not pp['bOverride_'..key])end
    end
end
print('PASS every vision mode and analog style: immediate disable, unchanged-style sensor switches, repeated enable/disable and exact camera restoration')

do
    -- Reproduce a loaded modular head that is absent from the scene-child list:
    -- both StaticFindObject class spellings return genuine invalid wrappers,
    -- while the actor's already loaded native superclass chain is authoritative.
    local state=select(1,session())
    local body,bodyOriginal,person=addActor(state,{slots=1})
    local face,faceOriginal=addActor(state,{slots=2,type=3})
    face.owner=person.actor;face.bVisible=false
    local faceAsset=face:GetSkinnedAsset()
    function face:GetSkinnedAsset()return null end
    face.SkinnedAsset=null;face.SkeletalMesh=null;face.SkeletalMeshAsset=null
    function face:GetSkeletalMeshAsset()return faceAsset end
    local meshClass=loaded['/Script/Engine.MeshComponent']
    local agentClass=loaded['/Script/Stalker2.Agent']
    local skinned=object()
    function skinned:IsAnyClass()return true end
    function skinned:GetFullName()return 'Object /Script/Engine:SkeletalMeshComponent'end
    function skinned:GetSuperStruct()return meshClass end
    body.class=skinned;face.class=skinned;person.actor.class=agentClass
    local scans=0
    function person.actor:K2_GetComponentsByClass(class)
        assert(class==meshClass);scans=scans+1
        return array({body,{type=function()return 'RemoteUnrealParam'end,get=function()return face end}})
    end
    local findBefore,loadBefore=StaticFindObject,LoadAsset
    StaticFindObject=function(path)
        if path:match('^/Script/Engine[%.:]MeshComponent$')or path:match('^/Script/Stalker2[%.:]Agent$')then return null end
        return findBefore(path)
    end
    LoadAsset=function(path)
        assert(not path:match('MeshComponent$')and not path:match('Agent$'),'native class resolution never synchronously loads a class')
        return loadBefore(path)
    end
    ready(state,6);assert(body.slots[0]==state.vision.material and face.writes==0 and scans>=1)
    face.bVisible=true;run(state,100,1)
    assert(face.slots[0]==state.vision.material and face.slots[1]==state.vision.material,
        'late visible head using GetSkeletalMeshAsset must join thermal body despite invalid lookup/property sentinels')
    vision.restore(state)
    StaticFindObject,LoadAsset=findBefore,loadBefore
    assert(body.slots[0]==bodyOriginal[0]and face.slots[0]==faceOriginal[0]and face.slots[1]==faceOriginal[1])
end
print('PASS actual-style missing class/property sentinels: bounded native ancestry resolves modular head; late LOD and GetSkeletalMeshAsset coverage restore exactly')

do
    local state=select(1,session())
    local mesh,originals,entry=addActor(state,{slots=2})
    local parentA,parentB=object(),object()
    function parentA:GetOwner()return entry.actor end
    function parentB:GetOwner()return entry.actor end
    mesh.parent=parentA
    ready(state,6);assert(mesh.slots[0]==state.vision.material)
    mesh.parent=parentB;run(state,20,.4)
    for slot,material in pairs(originals)do assert(mesh.slots[slot]==material,'LOD reparent cleans the captured baseline before rescan')end
    run(state,40,1.4);assert(mesh.slots[0]==state.vision.material)
    vision.restore(state)
    for slot,material in pairs(originals)do assert(mesh.slots[slot]==material,'leaving thermal after LOD reparent cannot retain a sensor as the original outfit')end
end
print('PASS same-owner LOD reparent, fresh rescan and final exit preserve the actual outfit instead of capturing thermal material as original')

do
    local state=select(1,session())
    local mesh,originals,entry=addActor(state,{slots=2})
    ready(state,6)
    local foreign=object();function foreign:GetWorld()return world end
    mesh.owner=foreign
    local writes=mesh.writes
    run(state,100,1);vision.restore(state)
    assert(mesh.writes==writes,'a transferred component receives neither sensor writes nor stale outfit restoration')
    assert(entry.actor.bHidden==nil and mesh.bVisible==nil and mesh.bHiddenInGame==nil,
        'vision coverage must never change native NPC/component visibility')

    state=select(1,session());mesh,originals,entry=addActor(state,{slots=2})
    ready(state,6);writes=mesh.writes
    mesh.fname='RecycledMeshSameAddress';run(state,100,1);vision.restore(state)
    assert(mesh.writes==writes,'recycled mesh cannot reacquire old material authority')
end
print('PASS thermal component transfer/recycle safety; no NPC visibility writes or restoration through stale native wrappers')

do
    local state=select(1,session())
    local mesh,originals=addActor(state,{slots=1})
    ready(state,6)
    -- A new real appearance can reuse an address. Pointer equality must not
    -- retain the old FName token and then strand our sensor during teardown.
    originals[0].fname='NewOutfitMaterialAtSameAddress'
    mesh.slots[0]=originals[0]
    run(state,20,.4)
    assert(mesh.slots[0]==state.vision.material)
    vision.restore(state)
    assert(mesh.slots[0]==originals[0]and mesh.slots[0].fname=='NewOutfitMaterialAtSameAddress',
        'fresh appearance identity replaces the captured source token before exact restoration')
end
print('PASS same-address appearance material refresh retains the latest source identity for restoration')

vision.WORK_STEPS=defaultWorkSteps.steps
vision.ARRAY_QUERIES=defaultWorkSteps.arrays
;(function()
    -- Real work counters, not scheduler counters: eight modular NPCs expose
    -- 96 meshes / 1152 opaque slots, with duplicate component-tree discovery.
    -- A single old target() call could read/write all 144 slots of one NPC.
    local state,post=session();local rows,people={},{}
    local calls={reads=0,writes=0,children=0,arrays=0}
    local function total()return calls.reads+calls.writes+calls.children+calls.arrays end
    for person=1,8 do
        local mesh,originals,entry=addActor(state,{slots=12})
        local components={mesh};people[#people+1]=entry
        local function remember(component,source)
            local readMaterial,writeMaterial=component.GetMaterial,component.SetMaterial
            local captured={}
            function component:GetMaterial(slot)
                calls.reads=calls.reads+1;captured[slot]=true
                return readMaterial(self,slot)
            end
            function component:SetMaterial(slot,material)
                calls.writes=calls.writes+1
                if material==state.vision.material then
                    for i=0,11 do assert(captured[i],'complete original baseline must precede the first sensor write')end
                end
                return writeMaterial(self,slot,material)
            end
            rows[#rows+1]={mesh=component,originals=source}
        end
        remember(mesh,originals)
        for _=2,12 do
            local part,source=addActor(state,{slots=12,type=3,actor=entry.actor})
            table.remove(state.worldExperiments.entries)
            components[#components+1]=part;part.parent=mesh;remember(part,source)
        end
        function entry.actor:K2_GetComponentsByClass(class)
            assert(class==loaded['/Script/Engine.MeshComponent']);calls.arrays=calls.arrays+1
            return array(components)
        end
        function mesh:GetNumChildrenComponents()return #components-1 end
        function mesh:GetChildComponent(index)
            calls.children=calls.children+1;return components[index+2]
        end
    end
    assert(vision.apply(state,9,log)) -- no LUT preparation confounds target work
    local peak,completed,completedFrame=0,false,0
    for frame=1,1800 do
        local before=total();vision.update(state,frame/60)
        local used=total()-before;peak=math.max(peak,used)
        assert(used<=vision.WORK_STEPS*4,'a frame must not drain a whole modular NPC or mesh audit')
        completed=true
        for _,row in ipairs(rows)do for slot in pairs(row.originals)do
            if row.mesh.slots[slot]~=state.vision.material then completed=false end
        end end
        if completed and calls.children>0 and calls.arrays>=8 then completedFrame=frame;break end
    end
    assert(completed and state.vision.stats.slots==1152,'every eligible modular slot must eventually receive the sensor')
    assert(peak>0 and peak<=defaultWorkSteps.steps*4 and calls.children>0 and calls.arrays>=8)
    print(string.format('Vision dense fixture: peak material/tree/array native calls per update=%d, full coverage after %d updates',peak,completedFrame))
    local replacement=object({BlendMode=0});rows[1].mesh.slots[0]=replacement;rows[1].originals[0]=replacement
    people[#people].expired=true
    for frame=1801,3000 do
        local before=total();vision.update(state,frame/60)
        assert(total()-before<=defaultWorkSteps.steps*4,'appearance reapply and departed-actor restoration share the same cap')
        if rows[1].mesh.slots[0]==state.vision.material and state.vision.actorCount==7 then break end
    end
    assert(state.vision.actorCount==7 and rows[1].mesh.slots[0]==state.vision.material)
    vision.restore(state)
    for _,row in ipairs(rows)do for slot,original in pairs(row.originals)do
        assert(row.mesh.slots[slot]==original,'dense scene exit restores all current original slots')
    end end
    assert(#post.WeightedBlendables.Array==1,'dense scene releases all retained originals')
end)()
print('PASS shipping work cap counts real material/tree calls in 8 dense NPCs / 96 meshes / 1152 slots; eventual full coverage, reapply and exact restoration')

;(function()
    -- Interrupt once while the original baseline is only partly pinned, then
    -- again while a complete baseline is partly written into the component.
    for _,phase in ipairs({'capture','write'})do
        local state,post=session();local mesh,originals=addActor(state,{slots=128})
        assert(vision.apply(state,9,log))
        local reached=false
        for frame=1,100 do
            vision.update(state,frame/60)
            local record=state.vision.meshes[mesh.id]
            if record then
                local n=0;for _ in pairs(record.capturing or {})do n=n+1 end
                reached=phase=='capture' and n>0 and n<128 and mesh.writes==0
                    or phase=='write' and record.capturing==nil and mesh.writes>0 and mesh.writes<128
            end
            if reached then break end
        end
        assert(reached,'fixture must stop inside the requested suspended component phase: '..phase)
        local prior=state.vision
        if phase=='capture'then assert(vision.apply(state,2,log));run(state,6,3)
        else vision.restore(state)end
        assert(prior.workJob==nil,'mode/exit must cancel suspended component work')
        for slot,original in pairs(originals)do assert(mesh.slots[slot]==original)end
        vision.restore(state);assert(#post.WeightedBlendables.Array==1,'partial baseline pins may not survive cancellation')
    end
end)()
print('PASS cancellation during partial 128-slot baseline capture and partial writes restores exactly and releases every staged pin')

;(function()
    local state=session();addActor(state,{slots=128})
    assert(vision.apply(state,9,log))
    local tick=0;vision.clock=function()tick=tick+.0006;return tick end
    vision.update(state,0)
    assert(state.vision.workSteps==1,'elapsed deadline must stop work before exhausting the hard cap')
    vision.clock=function()return 0 end
    local abandoned=state.vision
    local readyWarm=false
    for _=1,5 do readyWarm=vision.prewarm({world=world,camera=state.camera.CameraComponent},6,log)end
    assert(readyWarm)
    local before=nativeTouches;vision.abandon(state);vision.abandon(state)
    assert(nativeTouches==before,'epoch retirement must not even query IsValid/GetAddress on old wrappers')
    assert(not state.vision and abandoned.workJob==nil and abandoned.parts.retired
        and not abandoned.world and not abandoned.camera and not abandoned.material and next(abandoned.pins)==nil)
    vision.clearPrewarm();assert(nativeTouches==before,'abandoned global warm state cannot later restore old objects')
end)()
print('PASS elapsed work deadline and Lua-only epoch abandonment cancel jobs/material authority/prewarm without any native access')

;(function()
    local state,post,_,camera=session();local mesh,originals=addActor(state,{slots=3})
    assert(vision.apply(state,9,log));run(state,30)
    assert(mesh.slots[0]==state.vision.material)
    local g=state.vision;local originalHost=camera.PostProcessSettings
    camera.PostProcessSettings=setmetatable({}, {__index=function()error('departed camera host was read')end,
        __newindex=function()error('departed camera host was written')end})
    function camera:IsValid()error('departed camera component queried')end
    g.illuminator=object();function g.illuminator:K2_DestroyActor()error('departed illuminator queried')end
    g.lut={destroy=function()error('departed LUT queried')end}
    assert(vision.restoreTargets(state,{world=object()})==false)
    assert(mesh.slots[0]==g.material,'parked leases may not restore until the fresh world matches')
    function state.pawn:GetAddress()error('departed pawn queried')end
    function state.camera:GetAddress()error('departed camera actor queried')end
    assert(vision.restoreTargets(state,{world=world,pawn=object(),pc=object()}))
    for slot,original in pairs(originals)do assert(mesh.slots[slot]==original)end
    assert(g.workJob==nil and next(g.pins)~=nil,'material-only handoff must leave camera pins untouched')
    camera.PostProcessSettings=originalHost
    local before=nativeTouches;vision.abandon(state);assert(nativeTouches==before)
    assert(#post.WeightedBlendables.Array>1,'abandon must not compact a departed native host')
end)()
print('PASS same-world target-only restoration uses proven NPC leases without touching old camera/RT/illuminator hosts, then retires authority')

;(function()
    for _,phase in ipairs({'capture','write'})do
        local state,post=session();local mesh=addActor(state,{slots=128})
        assert(vision.apply(state,9,log));local reached=false
        for frame=1,100 do
            vision.update(state,frame/60)
            local r=state.vision.meshes[mesh.id]
            reached=r and (phase=='capture' and r.capturing and next(r.capturing)~=nil and mesh.writes==0
                or phase=='write' and mesh.writes>0 and mesh.writes<128)
            if reached then break end
        end
        assert(reached)
        local foreign=object();function foreign:GetWorld()return world end
        mesh.owner=foreign;local writes=mesh.writes
        run(state,180,3);vision.restore(state)
        assert(mesh.writes==writes,'resumed capture/write may not mutate a component transferred to another owner')
        assert(#post.WeightedBlendables.Array==1)
    end
    local state,post=session();local opts={slots=1};local mesh,originals=addActor(state,opts)
    assert(vision.apply(state,9,log));run(state,30)
    for slot=1,127 do originals[slot]=object({BlendMode=0});mesh.slots[slot]=originals[slot]end
    opts.slots=128
    local reached=false
    for frame=1,150 do
        vision.update(state,2+frame/60)
        local r=state.vision.meshes[mesh.id]
        if r and r.capturing and next(r.capturing)~=nil then reached=true;break end
    end
    assert(reached,'fixture must suspend newly generated slot capture on an existing thermal component')
    vision.restore(state)
    for slot,original in pairs(originals)do assert(mesh.slots[slot]==original)end
    assert(#post.WeightedBlendables.Array==1,'late-slot staged pins must also be cancelled')
end)()
print('PASS suspended work rechecks transferred-owner leases before writes; cancellation of 127 new late slots preserves every original and frees staged pins')

;(function()
    local state,post=session();local mesh,originals=addActor(state,{slots=128})
    assert(vision.apply(state,9,log));local captured=false
    for frame=1,100 do
        vision.update(state,frame/60)
        local r=state.vision.meshes[mesh.id]
        captured=r and r.capturing and r.capturing[0]~=nil and r.capturing[1]~=nil and mesh.writes==0
        if captured then break end
    end
    assert(captured)
    local latest=object({BlendMode=0});local optical=object({BlendMode=2})
    mesh.slots[0]=latest;mesh.slots[1]=optical
    originals[0]=latest;originals[1]=optical
    for frame=1,250 do
        vision.update(state,3+frame/60)
        if state.vision.stats.slots==127 then break end
    end
    assert(state.vision.stats.slots==127 and mesh.slots[0]==state.vision.material and mesh.slots[1]==optical,
        'deferred write must recheck latest appearance and retain a section that became translucent')
    vision.restore(state)
    for slot,original in pairs(originals)do assert(mesh.slots[slot]==original,'exit restores the newer appearance from before the deferred setter')end
    assert(#post.WeightedBlendables.Array==1)
end)()
print('PASS appearance changes between deferred capture/write refresh the baseline; newly translucent sections remain untouched and all new originals restore exactly')

;(function()
    vision.WORK_STEPS=1
    for _,phase in ipairs({'component-array','attached-array'})do
        local state=session();local mesh,_,entry=addActor(state,{slots=1})
        entry.name=entry.actor.fname
        local arrays,attached=0,0
        function entry.actor:K2_GetComponentsByClass()
            arrays=arrays+1;return array({mesh})
        end
        function entry.actor:GetAttachedActors()attached=attached+1 end
        assert(vision.apply(state,9,log));local reached=false
        for frame=1,40 do
            vision.update(state,frame/60)
            reached=phase=='component-array' and state.vision.stats.scans==1 and arrays==0
                or phase=='attached-array' and arrays==1 and attached==0
            if reached then break end
        end
        assert(reached)
        entry.actor.fname='ReusedActorDuringDiscovery'
        run(state,20,.7)
        assert(arrays==(phase=='component-array' and 0 or 1)and attached==0,
            'resumed discovery may not call native component/attachment getters on a replaced actor')
        vision.restore(state)
    end
    local state=session();local mesh,_,entry=addActor(state,{slots=1,renderer='groom'})
    local countReads,childReads=0,0
    function mesh:GetNumChildrenComponents()countReads=countReads+1;return 1 end
    function mesh:GetChildComponent()childReads=childReads+1;return null end
    assert(vision.apply(state,9,log));local reached=false
    for frame=1,60 do
        vision.update(state,frame/60)
        if countReads==1 and childReads==0 then reached=true;break end
    end
    assert(reached);mesh.fname='ReusedComponentBeforeChildRead';run(state,10,1)
    assert(childReads==0,'child traversal must recheck its queued component identity after yielding')
    vision.restore(state);vision.WORK_STEPS=defaultWorkSteps.steps
end)()
print('PASS suspended discovery revalidates exact actor/component identities before native array and child getters')

;(function()
    -- World changes can occur during idle prewarm, with no active FPV session.
    local state=session();local ready=false
    for _=1,5 do ready=vision.prewarm({world=world,camera=state.camera.CameraComponent},6,log)end
    assert(ready)
    local before=nativeTouches
    vision.abandon(nil);vision.abandon(nil);vision.clearPrewarm()
    assert(nativeTouches==before,'idle epoch disposal must forget global warm handles without querying a native host')
end)()
print('PASS idle nil-session epoch abandonment also retires global prewarm with zero native calls')

;(function()
    -- Mirror LuaMadeSimple::process_lua_function: native bindings reject an
    -- unregistered lua_State. A Lua-created coroutine is not registered by
    -- C++ Lua::new_thread(). This caused live candidates>0 / scans=0 because
    -- vision's protected IsValid() calls swallowed the registry error.
    vision.fixtureNativeState=coroutine.running();vision.fixtureNativeErrors=0
    local specimen=object()
    local unregistered=coroutine.create(function()return pcall(specimen.IsValid,specimen)end)
    local resumed,accepted,why=coroutine.resume(unregistered)
    assert(resumed and not accepted and tostring(why):find('lua_instances',1,true))
    assert(vision.fixtureNativeErrors==1);vision.fixtureNativeErrors=0
    local function exerciseCaller()
        local state,post=session();local body,originals,entry=addActor(state,{slots=7})
        local frame=0
        function entry.actor:K2_GetComponentsByClass()
            local born=frame;local values={body}
            -- Native return arrays may not be held across frame boundaries.
            return setmetatable({}, {__index=function(_,key)
                assert(frame==born,'a native temporary component array survived into a later frame')
                if key=='GetArrayNum'then return function()return #values end end
                return values[key]
            end})
        end
        assert(vision.apply(state,9,log));local done=false
        for tick=1,160 do
            frame=tick;vision.update(state,tick/60)
            assert(state.vision.arrayQueries<=defaultWorkSteps.arrays)
            done=state.vision.stats.slots==7
            if done then break end
        end
        assert(done and state.vision.stats.scans>0 and #state.vision.meshOrder==1,
            'registered caller must discover and heat NPC slots instead of silently rejecting every candidate')
        assert(vision.fixtureNativeErrors==0,'target work must never switch to an unregistered Lua state')
        vision.restore(state)
        for slot,original in pairs(originals)do assert(body.slots[slot]==original)end
        assert(#post.WeightedBlendables.Array==1)
    end
    exerciseCaller()
    -- EngineTick may itself be delivered on a C++-registered non-main state.
    -- The contract is preservation of the calling state, not isMain=true.
    local registered=coroutine.create(function()
        vision.fixtureNativeState=coroutine.running();exerciseCaller();return true
    end)
    assert(coroutine.resume(registered));assert(coroutine.status(registered)=='dead')
    assert(vision.fixtureNativeErrors==0)
    vision.fixtureNativeState=nil;vision.fixtureNativeErrors=nil
end)()
print('PASS UE4SS native registry contract: no Lua-created worker handoff, current caller preserved including registered non-main EngineTick, temporary arrays copied within their frame')

;(function()
    for _,failure in ipairs({'silent-once','throw-after-write','silent-always'})do
        local state,post=session();local mesh,originals=addActor(state,{slots=1})
        assert(vision.apply(state,9,log));run(state,40)
        local sensor=state.vision.material;assert(mesh.slots[0]==sensor)
        local setter=mesh.SetMaterial;local attempts=0
        function mesh:SetMaterial(slot,value)
            assert(vision.fixtureSensorDark(sensor),'owned HDR emitter must stop before the first mesh restore setter')
            assert(slot==0 and value==originals[0]);attempts=attempts+1
            if failure=='silent-always'or failure=='silent-once'and attempts==1 then return end
            setter(self,slot,value)
            if failure=='throw-after-write'then error('native exception after successful restore')end
        end
        local report=vision.restore(state)
        assert(report.materialsQuenched==1 and report.quenchFailures==0)
        assert(attempts==(failure=='throw-after-write'and 1 or 2),'restore retry must be bounded and use native readback')
        assert(report.slotsRestored==(failure=='silent-always'and 0 or 1))
        assert(report.slotsUnrestored==(failure=='silent-always'and 1 or 0))
        assert(mesh.slots[0]==(failure=='silent-always'and sensor or originals[0]))
        assert(vision.fixtureSensorDark(sensor),'even an unrestorable slot must not retain an emitting private MID')
        assert(not state.vision and #post.WeightedBlendables.Array==1)
        assert(logs[#logs]:find('Vision cleanup:',1,true),'cleanup must report real restoration outcome, including silent native failures')
    end
    local state=session();local mesh,_,entry=addActor(state,{slots=1})
    -- A null restoration baseline must not make a thrown getter look like
    -- successful native null readback. Keep the eligible real asset source.
    mesh.slots[0]=nil
    assert(vision.apply(state,9,log));run(state,40)
    assert(state.vision.stats.slots==1)
    local sensor=state.vision.material;local writes=mesh.writes
    function mesh:GetMaterial()error('native material getter unavailable during teardown')end
    local report=vision.restore(state)
    assert(report.slotsUnrestored==1 and report.slotsRetained==0 and mesh.writes==writes)
    assert(vision.fixtureSensorDark(sensor))
end)()
print('PASS thermal exit quenches private HDR before exact target restoration; silent failures retry once, throw-after-write uses readback, persistent failure is reported without retained emission or pins')

;(function()
    local state,post=session();local mesh,originals=addActor(state,{slots=2})
    local setter=mesh.SetMaterial;local instances={}
    function mesh:SetMaterial(slot,value)
        if state.vision and value==state.vision.material then return end
        setter(self,slot,value)
    end
    function mesh:CreateDynamicMaterialInstance(slot,parent,name)
        local mid=materialLibrary:CreateDynamicMaterialInstance(world,parent,name,0)
        instances[#instances+1]=mid;self.slots[slot]=mid;return mid
    end
    assert(vision.apply(state,9,log));run(state,40)
    local shared=state.vision.material;assert(#instances==2)
    ready(state,2);run(state,40,1)
    assert(vision.fixtureSensorDark(shared))
    for _,mid in ipairs(instances)do assert(vision.fixtureSensorDark(mid))end
    for slot,original in pairs(originals)do assert(mesh.slots[slot]==original)end
    assert(vision.apply(state,9,log));run(state,40,2)
    assert(#instances==2 and vision.fixtureSensorHot(shared,true))
    for _,mid in ipairs(instances)do assert(vision.fixtureSensorHot(mid,true))end
    local report=vision.restore(state)
    assert(report.materialsQuenched==3 and report.slotsRestored==2 and report.slotsUnrestored==0)
    for _,mid in ipairs(instances)do assert(vision.fixtureSensorDark(mid))end
    for slot,original in pairs(originals)do assert(mesh.slots[slot]==original)end
    assert(#post.WeightedBlendables.Array==1)
end)()
print('PASS passive mode and final exit quench all identity-owned shared/local MIDs; returning thermal reuses and reactivates only the bounded private cache')

;(function()
    for _,changed in ipairs({'owner','sensor-identity'})do
        local state,post=session();local mesh=addActor(state,{slots=1})
        assert(vision.apply(state,9,log));run(state,40)
        local sensor=state.vision.material;local writes=mesh.writes
        local vectorWrites=0;local vectorSetter=sensor.SetVectorParameterValue
        function sensor:SetVectorParameterValue(key,value)
            vectorWrites=vectorWrites+1;vectorSetter(self,key,value)
        end
        if changed=='owner'then
            mesh.owner=object();function mesh.owner:GetWorld()return world end
        else sensor.fname='UnrelatedMaterialAtReusedAddress'end
        local report=vision.restore(state)
        assert(mesh.writes==writes,'cleanup cannot restore a transferred mesh or replace a foreign/recycled material')
        if changed=='owner'then
            assert(vectorWrites==1 and vision.fixtureSensorDark(sensor) and report.slotsUnleased==1)
        else
            assert(vectorWrites==0 and report.materialsSkipped==1 and report.slotsForeign==1,
                'private-material authority requires full captured identity, not raw address/IsValid')
        end
        assert(#post.WeightedBlendables.Array==1)
    end
    local state=session();local mesh=addActor(state,{slots=1})
    local setter=mesh.SetMaterial;local cached
    function mesh:SetMaterial(slot,value)
        if state.vision and value==state.vision.material then return end
        setter(self,slot,value)
    end
    function mesh:CreateDynamicMaterialInstance(slot,parent,name)
        cached=materialLibrary:CreateDynamicMaterialInstance(world,parent,name,0)
        self.slots[slot]=cached;return cached
    end
    assert(vision.apply(state,9,log));run(state,40);ready(state,2);run(state,40,1)
    assert(vision.fixtureSensorDark(cached))
    cached.fname='ForeignMaterialAtCachedLocalAddress'
    local attempts=0
    local function rejectForeignWrite()attempts=attempts+1;error('foreign cached MID parameter write')end
    cached.SetScalarParameterValue=rejectForeignWrite;cached.SetVectorParameterValue=rejectForeignWrite
    cached.SetTextureParameterValue=rejectForeignWrite
    assert(vision.apply(state,9,log));run(state,40,2)
    assert(attempts==0 and mesh.slots[0]~=cached,
        'thermal reactivation must neither reparameterize nor reassign a recycled cached private MID')
    vision.restore(state);assert(attempts==0)
end)()
print('PASS transferred NPC ownership never grants a restore setter; private emission shutdown rejects a reused material identity and never mutates foreign parameters')

;(function()
    local state,post=session();local mesh,originals=addActor(state,{slots=1})
    assert(vision.apply(state,9,log));run(state,40)
    local sensor=state.vision.material;local vectorSetter=sensor.SetVectorParameterValue
    function sensor:SetVectorParameterValue(key,value)
        if value.R==0 and value.G==0 and value.B==0 then return end;vectorSetter(self,key,value)
    end
    local report=vision.restore(state)
    assert(report.quenchFailures==1 and report.materialsQuenched==0,'silent emission setter failure must be reported through parameter readback')
    assert(report.slotsRestored==1 and report.slotsUnrestored==0 and mesh.slots[0]==originals[0],
        'failed private emission shutdown may not abort exact outfit restoration')
    assert(#post.WeightedBlendables.Array==1)
end)()
print('PASS silent private-emission shutdown failure is diagnosed without preventing target material or engine-reference restoration')

;(function()
    local state,post=session();local mesh,originals=addActor(state,{slots=1})
    local setter=mesh.SetMaterial;local failedMID,attempts,rollbacks
    attempts,rollbacks=0,0
    function mesh:SetMaterial(slot,value)
        if value==originals[slot]then
            rollbacks=rollbacks+1
            assert(vision.fixtureSensorDark(failedMID),'a rejected fallback must be quenched before even a failed rollback')
            return
        end
        if state.vision and value==state.vision.material then return end
        setter(self,slot,value)
    end
    function mesh:CreateDynamicMaterialInstance(slot,parent,name)
        attempts=attempts+1
        failedMID=materialLibrary:CreateDynamicMaterialInstance(world,parent,name,0)
        function failedMID:SetTextureParameterValue()error('local texture parameter unavailable after emission was written')end
        self.slots[slot]=failedMID;return failedMID
    end
    assert(vision.apply(state,9,log));run(state,80)
    assert(attempts==1 and rollbacks==2 and vision.fixtureSensorDark(failedMID))
    assert(mesh.slots[0]==failedMID and #state.vision.meshOrder==0)
    assert(not next(state.vision.localMaterials)and not state.vision.pins[failedMID:GetAddress()],
        'failed private fallback cannot stay emitting after its bounded authority/pin is discarded')
    vision.restore(state);assert(#post.WeightedBlendables.Array==1)
end)()
print('PASS component fallback parameter failure plus silent original-rollback rejection quenches the private MID before discarding its lease, with two bounded restore attempts and no repeated allocation')

;(function()
    local priorSteps,priorArrays=vision.WORK_STEPS,vision.ARRAY_QUERIES
    -- One indivisible native phase consumes an entire frame in a stalled
    -- game. A large NPC must not prevent the other visible bodies heating.
    vision.WORK_STEPS=1;vision.ARRAY_QUERIES=1
    local state,post=session();local heavy,originals,person=addActor(state,{slots=128})
    local heavyArrays=0
    function person.actor:K2_GetComponentsByClass()
        heavyArrays=heavyArrays+1;return array({heavy})
    end
    local small={}
    for _=1,8 do
        local mesh,source=addActor(state,{slots=1});small[#small+1]={mesh=mesh,source=source}
    end
    assert(vision.apply(state,9,log))
    local heatedAt
    for frame=1,200 do
        vision.update(state,frame*.5)
        local complete=true
        for _,row in ipairs(small)do if row.mesh.slots[0]~=state.vision.material then complete=false end end
        if complete then heatedAt=frame;break end
    end
    assert(heatedAt,'eight small bodies must heat before a128slot NPC can monopolize200budgeted updates')
    assert(heavy.slots[0]==originals[0]and heavyArrays==0,
        'other bodies must heat while the dense body baseline is still incomplete, before its attachment enumeration')
    for frame=201,1800 do
        vision.update(state,frame*.5)
        if heavy.slots[127]==state.vision.material and heavyArrays>0 then break end
    end
    for slot in pairs(originals)do assert(heavy.slots[slot]==state.vision.material,'dense mesh still receives eventual full coverage')end
    assert(heavyArrays>0 and #state.vision.primaryWork+ #state.vision.backgroundWork<=vision.MAX_ACTORS,
        'background attachments resume and continuation queues remain bounded')
    vision.restore(state)
    for slot,value in pairs(originals)do assert(heavy.slots[slot]==value)end
    for _,row in ipairs(small)do assert(row.mesh.slots[0]==row.source[0])end
    assert(#post.WeightedBlendables.Array==1)
    vision.WORK_STEPS=priorSteps;vision.ARRAY_QUERIES=priorArrays
    print(string.format('Vision fairness fixture:8other bodies heated after%d single-phase frames before128slot body/attachments; full coverage and exact exit restore',heatedAt))
end)()
print('PASS body-first round-robin heat coverage prevents one dense NPC starving other bodies under long frame gaps; background details still complete')

;(function()
    local oldSteps,oldArrays=vision.WORK_STEPS,vision.ARRAY_QUERIES
    vision.WORK_STEPS=1;vision.ARRAY_QUERIES=1
    local state,post=session();local pieces,held={},{ }
    for _=1,6 do
        local body,originals,entry=addActor(state,{slots=1})
        local owned={body};pieces[#pieces+1]={mesh=body,source=originals}
        for _=1,2 do
            local part,source=addActor(state,{slots=1,type=3,actor=entry.actor})
            table.remove(state.worldExperiments.entries);part.parent=body
            owned[#owned+1]=part;pieces[#pieces+1]={mesh=part,source=source}
        end
        entry.actor.agent=true
        local equipment,source,equipmentEntry=addActor(state,{slots=128,type=3})
        table.remove(state.worldExperiments.entries);held[#held+1]={mesh=equipment,source=source}
        function equipmentEntry.actor:GetAttachParentActor()return entry.actor end
        function entry.actor:GetAttachedActors(out)out[1]=equipmentEntry.actor end
        function entry.actor:K2_GetComponentsByClass()return array(owned)end
        function equipmentEntry.actor:K2_GetComponentsByClass()return array({equipment})end
    end
    assert(vision.apply(state,9,log))
    local completedAt
    for frame=1,400 do
        vision.update(state,frame*.5)
        local complete=true
        for _,row in ipairs(pieces)do if row.mesh.slots[0]~=state.vision.material then complete=false end end
        if complete then completedAt=frame;break end
    end
    assert(completedAt,'heads/outfits of all6NPCs must receive body-priority coverage')
    for _,row in ipairs(held)do assert(row.mesh.slots[0]==row.source[0],'dense held equipment must not precede visible body pieces')end
    vision.restore(state)
    for _,row in ipairs(pieces)do assert(row.mesh.slots[0]==row.source[0])end
    for _,row in ipairs(held)do for slot,value in pairs(row.source)do assert(row.mesh.slots[slot]==value)end end
    assert(#post.WeightedBlendables.Array==1)
    vision.WORK_STEPS=oldSteps;vision.ARRAY_QUERIES=oldArrays
    print(string.format('Vision modular priority fixture:18body/head/outfit meshes across6NPCs heated after%dsingle-phase frames before dense held equipment',completedAt))
end)()
print('PASS modular skinned body parts receive fair priority over held actors while exact ownership and cancellation restoration remain intact')

;(function()
    local priorSteps,priorArrays,priorClock=vision.WORK_STEPS,vision.ARRAY_QUERIES,vision.clock
    -- Charge reflected validity/address getters against the real scheduler
    -- deadline. Unlike a fixed clock or a one-step cap, selection, ownership
    -- checks and material phases all consume this same frame budget.
    vision.WORK_STEPS=0
    local state,post=session();assert(vision.apply(state,9,log))
    for frame=1,5 do vision.update(state,frame/35)end
    local first,firstSource,entry=addActor(state,{slots=32})
    local actor=entry.actor;local retired={{mesh=first,source=firstSource}}
    vision.WORK_STEPS=priorSteps;vision.ARRAY_QUERIES=1
    vision.fixtureNativeCost=.000004;vision.fixtureNativeTime=0;vision.clock=function()return vision.fixtureNativeTime end
    vision.update(state,1)
    local g=state.vision;local id=actor:GetAddress();local old=g.actors[id]
    assert(old and g.pendingScans==1 and #g.primaryWork==1 and g.meshes[first.id].busy,
        'native getter cost must leave the first material transaction queued')
    local latest,latestSource,tracked
    for generation=1,3 do
        latest,latestSource=addActor(state,{slots=3,type=3,actor=actor})
        table.remove(state.worldExperiments.entries)
        actor.Mesh=latest
        -- The scanner can publish a new row while the previous transaction
        -- is paused. The actor identity is unchanged; its body can also change.
        entry={actor=actor,mesh=latest,type=1,position={X=0,Y=0,Z=0}}
        state.worldExperiments.entries[1]=entry
        g.workTurn=0
        vision.update(state,1+generation/35)
        tracked=g.actors[id]
        assert(tracked and tracked~=old and tracked.entry==entry,
            'replacement cache row must start its own tracked generation')
        assert(g.meshes[latest.id]and g.meshes[latest.id].ownership.root==tracked.root,
            'new body transaction must exist before older queued scans cancel')
        if generation<3 then retired[#retired+1]={mesh=latest,source=latestSource}end
        old=tracked
    end
    local completeAt
    for frame=1,900 do
        vision.update(state,2+frame/35)
        assert(g.actors[id]==tracked and g.actorCount==1,
            'an older queued scan cannot retire the current actor generation')
        local current=g.meshes[latest.id]
        assert(not current or not current.retiring,
            'old generation cancellation cannot retire the new body record')
        assert(g.pendingScans>=0 and g.pendingScans<=4 and g.initialScans>=0
            and g.initialScans<=g.pendingScans and #(g.primaryWork or {})+#(g.backgroundWork or {})<=4,
            'row replacement must leave a bounded, consistently counted queue')
        local complete=g.pendingScans==0
        for slot in pairs(latestSource)do if latest.slots[slot]~=g.material then complete=false end end
        for _,row in ipairs(retired)do
            for slot,source in pairs(row.source)do if row.mesh.slots[slot]~=source then complete=false end end
        end
        if complete then completeAt=frame;break end
    end
    assert(completeAt,'native-cost frames must eventually heat the latest body and restore retired bodies')
    vision.restore(state)
    for slot,source in pairs(latestSource)do assert(latest.slots[slot]==source)end
    assert(#post.WeightedBlendables.Array==1)
    vision.fixtureNativeCost=0;vision.fixtureNativeTime=0
    vision.WORK_STEPS,vision.ARRAY_QUERIES,vision.clock=priorSteps,priorArrays,priorClock
    print(string.format('Vision replacement fixture: latest body heated and3retired bodies restored after%dnative-cost35FPSupdates',completeAt))
end)()
print('PASS queued stale scans retire only their own actor/root generation during cache-row and body replacement, with native getter cost and bounded eventual coverage')

;(function()
    local priorSteps,priorArrays,priorClock=vision.WORK_STEPS,vision.ARRAY_QUERIES,vision.clock
    vision.WORK_STEPS=0
    local state,post=session();assert(vision.apply(state,9,log))
    for frame=1,5 do vision.update(state,frame/35)end
    local bodies={}
    for _=1,29 do
        local mesh,source,entry=addActor(state,{slots=7})
        entry.key=entry.actor:GetAddress();entry.name=entry.actor:GetFName()
        bodies[#bodies+1]={mesh=mesh,source=source,entry=entry}
    end
    vision.WORK_STEPS=priorSteps;vision.ARRAY_QUERIES=1
    vision.fixtureNativeCost=.000008;vision.fixtureNativeTime=0;vision.clock=function()return vision.fixtureNativeTime end
    local g=state.vision;local completeAt
    for frame=1,300 do
        if frame==35 then
            for i=1,3 do
                local row=bodies[i];row.tracked=assert(g.actors[row.entry.key]);row.writes=row.mesh.writes
                row.entry.suspended=true
            end
        elseif frame==42 then for i=1,3 do bodies[i].entry.suspended=false end end
        vision.update(state,frame/35)
        if frame>=35 and frame<42 then
            for i=1,3 do
                local row=bodies[i]
                assert(g.actors[row.entry.key]==row.tracked and row.mesh.writes==row.writes,
                    'temporary missing scanner sample must pause writes without retiring the actor generation')
            end
        end
        assert(g.workSteps<=priorSteps and g.arrayQueries<=1 and g.pendingScans<=29
            and #(g.primaryWork or {})+#(g.backgroundWork or {})<=29,
            'native-cost discovery and paused rows must preserve shipping phase/query and queue bounds')
        local complete=true
        for _,row in ipairs(bodies)do
            for slot in pairs(row.source)do if row.mesh.slots[slot]~=g.material then complete=false end end
        end
        if complete then completeAt=frame;break end
    end
    assert(completeAt,
        '29 pending NPC bodies must heat within300 native-cost35FPSupdates; reflected rediscovery cannot consume their phase budget')
    vision.restore(state)
    for _,row in ipairs(bodies)do for slot,source in pairs(row.source)do assert(row.mesh.slots[slot]==source)end end
    assert(#post.WeightedBlendables.Array==1)
    vision.fixtureNativeCost=0;vision.fixtureNativeTime=0
    vision.WORK_STEPS,vision.ARRAY_QUERIES,vision.clock=priorSteps,priorArrays,priorClock
    print(string.format('Vision getter-cost fixture:29NPCs/203slots heated after%dupdates at35FPS, including3temporarily suspended rows',completeAt))
end)()
print('PASS pending keyed rows avoid reflected rediscovery; transient scanner suspension preserves generations and all bodies heat under a shared native getter deadline')

;(function()
    local priorSteps=vision.WORK_STEPS
    local state,post=session();local growing=addActor(state,{slots=1})
    local slots=1;function growing:GetNumMaterials()return slots end
    ready(state,9);run(state,60,1)
    local blocked,blockedSource,entry=addActor(state,{slots=32})
    entry.key=entry.actor:GetAddress();entry.name=entry.actor:GetFName()
    vision.WORK_STEPS=1
    local g=state.vision;local pausedAt,tracked
    for frame=1,300 do
        local now=3+frame/35;vision.update(state,now)
        local r=g.meshes[blocked.id]
        if r and r.capturing and next(r.capturing)then
            pausedAt=now;tracked=g.actors[entry.key];break
        end
    end
    assert(pausedAt and tracked and g.initialScans>0,'fixture must pause an initial scan after retaining a real original')
    entry.suspended=true;local blockedWrites=blocked.writes
    local outfit,late=object({BlendMode=0}),object({BlendMode=0})
    growing.slots[0]=outfit;growing.slots[1]=late;slots=2
    growing:GetSkinnedAsset().Materials[2]={MaterialInterface=late}
    local newcomer,newSource=addActor(state,{slots=1})
    local completeAt
    for frame=1,600 do
        local now=pausedAt+frame/35;vision.update(state,now)
        if frame<=10 then
            assert(g.actors[entry.key]==tracked and blocked.writes==blockedWrites,
                'a short missing sample must preserve its generation without writing or restoring slots')
        end
        assert(g.pendingScans>=0 and g.pendingScans<=vision.MAX_ACTORS and g.initialScans>=0
            and g.initialScans<=g.pendingScans and #g.primaryWork+#g.backgroundWork<=vision.MAX_ACTORS)
        if not g.actors[entry.key]and not g.meshes[blocked.id]and g.initialScans==0
            and growing.slots[0]==g.material and growing.slots[1]==g.material and newcomer.slots[0]==g.material then
            completeAt=frame;break
        end
    end
    assert(completeAt and completeAt/35>=vision.SUSPEND_SECONDS,
        'permanent suspension must retire after its grace and unblock newcomers, outfit repairs and late-slot audits')
    for slot,original in pairs(blockedSource)do
        assert(blocked.slots[slot]==original and not g.pins[original:GetAddress()],
            'timed-out capture must restore and release every retained original')
    end
    vision.restore(state)
    assert(growing.slots[0]==outfit and growing.slots[1]==late and newcomer.slots[0]==newSource[0])
    assert(#post.WeightedBlendables.Array==1)
    vision.WORK_STEPS=priorSteps
end)()
print('PASS permanent scanner suspension has a bounded grace, releases initial-scan and pin retention, and permits new bodies, outfit repairs and late-slot audits')

;(function()
    local priorSteps=vision.WORK_STEPS
    for _,busy in ipairs({false,true})do
        local state,post=session();ready(state,9)
        local mesh,source,entry=addActor(state,{slots=busy and 16 or 1})
        entry.key=entry.actor:GetAddress();entry.name=entry.actor:GetFName()
        vision.WORK_STEPS=1;local g=state.vision;local reached
        for frame=1,300 do
            vision.update(state,1+frame/35)
            local r=g.meshes[mesh.id]
            if busy and r and r.capturing and next(r.capturing)
                or not busy and r and not r.busy and mesh.slots[0]==g.material then reached=true;break end
        end
        assert(reached,'range fixture must reach its pending or completed material transaction')
        entry.suspended=true;state.flight.p.x=200
        -- Hold EngineTick time fixed: retirement must follow scalar range,
        -- independently of the suspension grace or native rediscovery.
        for _=1,300 do
            vision.update(state,20)
            if not g.actors[entry.key]and not g.meshes[mesh.id]and g.initialScans==0 then break end
        end
        assert(not g.actors[entry.key]and not g.meshes[mesh.id]and g.initialScans==0,
            'suspended actors outside the camera range must retire even before their grace elapses')
        for slot,original in pairs(source)do assert(mesh.slots[slot]==original)end
        vision.restore(state);assert(#post.WeightedBlendables.Array==1)
    end
    vision.WORK_STEPS=priorSteps
end)()
print('PASS scalar camera range retires suspended busy and completed transactions immediately, with exact restoration and no grace-clock advance')

;(function()
    local priorSteps=vision.WORK_STEPS
    local state,post=session();ready(state,9)
    local old,oldSource,entry=addActor(state,{slots=16})
    entry.key=entry.actor:GetAddress();entry.name=entry.actor:GetFName()
    vision.WORK_STEPS=1;local g=state.vision;local captured
    for frame=1,300 do
        vision.update(state,1+frame/35)
        local r=g.meshes[old.id]
        if r and r.capturing and next(r.capturing)then captured=true;break end
    end
    assert(captured)
    local previous=g.actors[entry.key];entry.suspended=true
    vision.update(state,20)
    local latest,latestSource=addActor(state,{slots=1,type=3,actor=entry.actor})
    table.remove(state.worldExperiments.entries);entry.actor.Mesh=latest
    local replacement={actor=entry.actor,mesh=latest,key=entry.key,name=entry.name,type=1,position={X=0,Y=0,Z=0}}
    state.worldExperiments.entries[1]=replacement
    local transferred=object();function transferred:GetWorld()return world end
    old.owner=transferred;local oldWrites=old.writes
    -- Publish the replacement generation after the old grace has elapsed,
    -- before selecting its delayed continuation again.
    g.workTurn=0;vision.update(state,21.1)
    local current=assert(g.actors[entry.key]);assert(current~=previous)
    for frame=1,600 do
        vision.update(state,21.1+frame/35)
        local row=g.actors[entry.key]
        assert(row==current,'a stale timeout cannot remove the replacement actor generation')
        assert(old.writes==oldWrites,'timeout or old-generation cancellation cannot restore a transferred mesh')
        if current and not g.meshes[old.id]and latest.slots[0]==g.material and g.initialScans==0 then break end
    end
    assert(current and g.actors[entry.key]==current and g.actorCount==1 and #g.actorOrder==1
        and g.actorOrder[1]==entry.key and not g.meshes[old.id]and latest.slots[0]==g.material,
        'timed-out replaced work cannot remove the replacement actor generation or its body transaction')
    for _,original in pairs(oldSource)do assert(not g.pins[original:GetAddress()])end
    vision.restore(state)
    assert(old.writes==oldWrites and latest.slots[0]==latestSource[0]and #post.WeightedBlendables.Array==1)
    vision.WORK_STEPS=priorSteps
end)()
print('PASS suspended replacement cancellation preserves the current actor generation and still rejects restoration to transferred component ownership')

;(function()
    local priorSteps,priorArrays,priorClock=vision.WORK_STEPS,vision.ARRAY_QUERIES,vision.clock
    vision.WORK_STEPS=0;vision.clock=function()return 0 end
    local state,post=session();assert(vision.apply(state,9,log));run(state,5)
    local bodies={}
    for _=1,27 do
        local body,source,entry=addActor(state,{slots=1})
        entry.key=entry.actor:GetAddress();entry.name=entry.actor:GetFName();entry.mesh=body
        local root=object({owner=entry.actor});entry.actor.RootComponent=root;body.parent=root
        function root:GetOwner()return self.owner end
        function root:GetWorld()return world end
        local children={}
        for i=1,100 do
            local child=object({owner=entry.actor,parent=root})
            function child:GetOwner()return self.owner end
            function child:GetWorld()return world end
            function child:GetNumChildrenComponents()return 0 end
            children[i]=child
        end
        function root:GetNumChildrenComponents()return #children end
        function root:GetChildComponent(i)return children[i+1]end
        local row={body=body,source=source,entry=entry,root=root}
        function entry.actor:K2_GetComponentsByClass()return row.waist and {body,row.waist}or {body}end
        function entry.actor:GetAttachedActors()return {}end
        bodies[#bodies+1]=row
    end
    vision.WORK_STEPS=defaultWorkSteps.steps;vision.ARRAY_QUERIES=defaultWorkSteps.arrays
    local g=state.vision;local primaryDone
    for frame=1,300 do
        vision.update(state,frame/24.4)
        local all=true
        for _,row in ipairs(bodies)do if row.body.slots[0]~=g.material then all=false end end
        if all and g.initialScans==0 then primaryDone=frame;break end
    end
    assert(primaryDone and g.pendingScans>=27 and #(g.primaryWork or {})==0,
        'all27primary bodies must release the initial barrier while dense background scans remain')
    local outfit=object({BlendMode=0});bodies[1].body.slots[0]=outfit
    local waist,waistSource=addActor(state,{slots=2,type=3,actor=bodies[1].entry.actor})
    table.remove(state.worldExperiments.entries);waist.parent=bodies[1].root;bodies[1].waist=waist
    local repairedAt
    for frame=1,150 do
        vision.update(state,(primaryDone+frame)/24.4)
        assert(g.workSteps<=defaultWorkSteps.steps and g.arrayQueries<=defaultWorkSteps.arrays,
            'body revisits and attachment fairness retain the shipping phase and query caps')
        assert(g.pendingScans>=0 and g.pendingScans<=vision.MAX_WORK_SCANS
            and g.initialScans>=0 and g.initialScans<=g.pendingScans)
        local queuedScans={};local pendingBodies,pendingBackgrounds={},{}
        for _,queue in ipairs({g.primaryWork or {},g.backgroundWork or {}})do
            for _,head in ipairs(queue)do
                local job=head
                while job do
                    if job.kind=='scan'then
                        assert(not queuedScans[job],'a scan has only one queued continuation chain')
                        queuedScans[job]=true
                        local tokens=job.priority and pendingBodies or pendingBackgrounds
                        assert(not tokens[job.tracked],'one generation cannot retain duplicate body/background scans')
                        tokens[job.tracked]=job
                        assert((job.priority and job.tracked.pending or job.tracked.backgroundPending)==job,
                            'queued continuation must retain its own exact generation token')
                    end
                    job=job.parent
                end
            end
        end
        local scanCount=0;for _ in pairs(queuedScans)do scanCount=scanCount+1 end
        assert(scanCount==g.pendingScans and #(g.primaryWork or {})+#(g.backgroundWork or {})<=vision.MAX_WORK_SCANS+vision.MAX_MESHES,
            'scan accounting excludes separate bounded standalone mesh audit/restore chains')
        if bodies[1].body.slots[0]==g.material and waist.slots[0]==g.material and waist.slots[1]==g.material then
            repairedAt=frame;break
        end
    end
    assert(repairedAt,'outfit repairs and a late waist must heat within150updates despite27dense background trees')
    assert(g.pendingScans>0,'the regression must repair the body before attachment traversal drains')
    vision.restore(state)
    assert(bodies[1].body.slots[0]==outfit,'restoration must retain the latest real outfit')
    for i=2,#bodies do assert(bodies[i].body.slots[0]==bodies[i].source[0])end
    for slot,source in pairs(waistSource)do assert(waist.slots[slot]==source)end
    assert(#post.WeightedBlendables.Array==1)
    vision.WORK_STEPS,vision.ARRAY_QUERIES,vision.clock=priorSteps,priorArrays,priorClock
    print(string.format('Vision dense background revisit fixture:27NPCs/2700scene children; outfit and late waist repaired after%dupdates before background completion',repairedAt))
end)()

;(function()
    local priorSteps,priorArrays=vision.WORK_STEPS,vision.ARRAY_QUERIES
    vision.WORK_STEPS=0
    local state,post=session();assert(vision.apply(state,9,log));run(state,5)
    local body,source,entry=addActor(state,{slots=1})
    entry.key=entry.actor:GetAddress();entry.name=entry.actor:GetFName();entry.mesh=body
    function entry.actor:K2_GetComponentsByClass()return {body}end
    function entry.actor:GetAttachedActors()return {}end
    function body:GetNumChildrenComponents()return 0 end
    vision.WORK_STEPS=1;vision.ARRAY_QUERIES=1
    local g=state.vision;local tracked,background,readyAt
    for frame=1,300 do
        vision.update(state,frame/35)
        tracked=g.actors[entry.key];background=tracked and tracked.backgroundPending
        if background and background.stage=='tree'and not background.components[background.componentIndex]then
            readyAt=frame;break
        end
    end
    assert(readyAt and not tracked.pending,'fixture must stop immediately before an old background scan completes')
    tracked.nextScan=0;g.workTurn=0
    vision.update(state,20)
    local bodyJob=tracked.pending
    assert(bodyJob and bodyJob~=background and g.pendingScans==2,
        'the same generation must permit one new primary body token beside its existing background token')
    local finished
    for frame=1,64 do
        -- A standalone mesh audit may already share this lower queue. Rotate
        -- only that fair lane until the old attachment continuation finishes.
        g.workTurn=3;vision.update(state,20+frame/100)
        if not tracked.backgroundPending then finished=true;break end
    end
    assert(finished and tracked.pending==bodyJob and bodyJob.counted and g.pendingScans==1,
        'old background completion cannot clear a newer body token or double-decrement scan accounting')
    vision.restore(state)
    assert(body.slots[0]==source[0]and #post.WeightedBlendables.Array==1)
    vision.WORK_STEPS,vision.ARRAY_QUERIES=priorSteps,priorArrays
end)()
print('PASS body/background generation tokens permit bounded body refreshes, fair attachment progress, exact accounting and outfit restoration without waiting for dense trees')
