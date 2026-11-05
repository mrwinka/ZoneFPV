-- Runtime contracts plus an algebraic reference for the shipped DXIL divide.
-- This fixture does not render pixels or validate the final tone-mapped image.
ZONEFPV_VISION_FIXTURE_ONLY=true
local f=dofile('tests/vision_test.lua')
ZONEFPV_VISION_FIXTURE_ONLY=nil
local vision=f.vision
local asset=assert(vision.assets.surface_compensated)
local stem='__MI_PBR_Cloth_generated_e18edda276bf279c1410e03948b76937'
assert(asset.path=='/Game/_Stalker_2/Materials/NewShaders/MasterMaterial/Instance/'..stem..'.'..stem)
assert(asset.shaded and asset.default_lit and asset.skeletal_usage and asset.masked and asset.exposure_compensated)
assert(asset.color_parameter=='Tint_channelR' and asset.emissive_parameter=='EmissiveColor'
    and asset.intensity_parameter=='EmissiveMult')
local vt='/Game/_Stalker_2/textures/Swatches_parallax/'
local white=vt..'T_white_VT.T_white_VT'
local normal=vt..'T_normal_VT.T_normal_VT'
local bindings={Diffuse_VT=white,TintMask_VT=white,RMAE_VT=white,Normal_VT=normal}
for parameter,path in pairs(bindings)do assert(asset.texture_bindings[parameter]==path)end
f.loaded[asset.path]=f.object({bUsedWithSkeletalMesh=true})
f.loaded[white]=f.object({VirtualTextureStreaming=true,alpha=1})
f.loaded[normal]=f.object({VirtualTextureStreaming=true,neutralNormal=true})
local albedo={skin=.82,clothing=.50,gear=.28,metal=.12}
local heat={skin=1,clothing=.35,gear=.12,metal=.04}
local tiers={'skin','clothing','gear','metal','clothing'}
local paths={'/Game/characters/materials/generic/MI_HumanSkin',
    '/Game/characters/materials/cloth/MI_uniform_cloth',
    '/Game/characters/materials/equipment/MI_helmet',
    '/Game/characters/materials/metal/MI_steel',
    '/Game/characters/materials/ful/MI_ful_sta_01_a'}
local scalars={EmissiveMult=1,EmissivePower=1,Metallic_intensity=0,Roughness_Intensity=1,
    AO_Intensity=1,Falloff_Brightness=1,['WaterLineGradient_(SETUP)']=0}
local vectors={['Surface_Type_BaseColor_MinDark_(SETUP_ONLY)']={R=1,G=1,B=1,A=1},
    ['Surface_Type_Normals_Smooth_(SETUP_ONLY)']={R=1,G=1,B=1,A=1},
    ['Surface_Type_Saturation_Max_(SETUP_ONLY)']={R=0,G=0,B=0,A=0}}
local function close(actual,expected,why)
    assert(type(actual)=='number' and math.abs(actual-expected)<1e-10,why)
end
local function name(material,path)
    function material:GetFullName()return 'MaterialInstanceConstant '..path end
end
local function vector(actual,expected,why)
    assert(actual,why)
    for _,axis in ipairs({'R','G','B','A'})do close(actual[axis],expected[axis],why..' '..axis)end
end
local function colour(level,fusion)
    return {R=level,G=fusion and level/16 or level,B=fusion and level/4096 or level,A=1}
end
local function referenceEmission(material,channel,exposure,maskAlpha)
    local p=material.parameters
    -- The cooked permutation squares alpha, applies multiplier and power,
    -- divides by eye adaptation, then undergoes the scene exposure gain.
    -- This is a steady-state pre-tonemap model, not a renderer substitute.
    return ((p.EmissiveColor[channel]*maskAlpha^2*p.EmissiveMult)^p.EmissivePower/exposure)*exposure
end
local function parameters(material,tier,fusion)
    local p=material.parameters
    vector(p.Tint_channelR,colour(albedo[tier],fusion),tier..' lit base colour')
    vector(p.EmissiveColor,colour(heat[tier],fusion),tier..' normalized heat')
    for parameter,value in pairs(scalars)do close(p[parameter],value,'scalar '..parameter)end
    for parameter,value in pairs(vectors)do vector(p[parameter],value,'neutral cloth control '..parameter)end
    for parameter,path in pairs(bindings)do
        assert(p[parameter]==f.loaded[path] and p[parameter].VirtualTextureStreaming,
            'every shared and component MID requires the verified VT binding '..parameter)
    end
    assert(p.RMAE_VT.alpha==1 and p.TintMask_VT.alpha==1 and p.Normal_VT.neutralNormal,
        'opaque squared mask and neutral tangent normal must be coherent')
    assert(p.BaseColorTexture==nil and p.NormalTexture==nil,'non-VT glTF samplers must not leak into this parent')
    local expected=colour(heat[tier],fusion)
    for _,exposure in ipairs({1/1024,1/16,1,16})do
        for _,channel in ipairs({'R','G','B'})do
            close(referenceEmission(material,channel,exposure,p.RMAE_VT.alpha),expected[channel],
                'inverse-exposure reference must retain the requested channel target')
        end
    end
    close(referenceEmission(material,'R',1,.5),heat[tier]/4,'the actual squared-alpha mask must affect the reference')
end
local function exposureSnapshot(post)
    local result={}
    for key,value in pairs(post)do
        if key:find('AutoExposure',1,true) or key:find('LocalExposure',1,true)then result[key]=value end
    end
    return result
end
local function enrichExposure(post,method)
    post.AutoExposureMethod=method;post.bOverride_AutoExposureMethod=false
    post.AutoExposureBiasCurve=f.object();post.bOverride_AutoExposureBiasCurve=true
    post.AutoExposureMeterMask=f.object();post.bOverride_AutoExposureMeterMask=false
    post.LocalExposureHighlightContrastCurve=f.object();post.bOverride_LocalExposureHighlightContrastCurve=true
    post.LocalExposureShadowContrastCurve=f.object();post.bOverride_LocalExposureShadowContrastCurve=false
    for key,value in pairs({AutoExposureMinBrightness=-6,AutoExposureMaxBrightness=10,AutoExposureSpeedUp=3,
        AutoExposureSpeedDown=1,AutoExposureLowPercent=10,AutoExposureHighPercent=90,
        LocalExposureHighlightThreshold=.8,LocalExposureShadowThreshold=.3})do
        post[key]=value;post['bOverride_'..key]=false
    end
    return exposureSnapshot(post)
end
local function exposureMatches(post,expected,passive)
    local actual=exposureSnapshot(post)
    for key,value in pairs(expected)do
        if not passive or (key~='AutoExposureBias' and key~='bOverride_AutoExposureBias')then
            assert(actual[key]==value,'compensated thermal must preserve exposure field '..key)
        end
    end
    for key in pairs(actual)do assert(expected[key]~=nil,'new exposure override '..key)end
    assert(post.AutoExposureMethod~=2,'compensated thermal must retain automatic exposure')
end
local function restored(rows)
    for _,row in ipairs(rows)do
        for slot,source in pairs(row.source)do assert(row.mesh.slots[slot]==source,'restore latest exact original')end
    end
end
local function shared(g)
    local result={}
    for _,tier in ipairs({'skin','clothing','gear','metal'})do result[#result+1]=assert(g.surfaceMaterials[tier])end
    return result
end
local function quenched(materials)
    for _,material in ipairs(materials)do
        assert(material.parameters.EmissiveMult==0,'all private compensated emitters must quench')
        close(referenceEmission(material,'R',1/1024,1),0,'quenched reference emission')
    end
end
for tier,value in pairs(heat)do
    assert(vision.COMPENSATED_HEAT[tier]==value and value>0 and value<=1,
        'compensated tiers are bounded normalized targets rather than 4096 scene-linear radiance')
end
assert(heat.skin>heat.clothing and heat.clothing>heat.gear and heat.gear>heat.metal)

do
    -- A mounted parent with an unavailable VT dependency must select the
    -- complete glTF fallback before allocating a broken primary material.
    local fallback=vision.assets.surface_lit
    f.loaded[fallback.path]=f.object({bUsedWithSkeletalMesh=true})
    f.loaded[fallback.neutral_normal]=f.object()
    local neutral=f.loaded[normal];f.loaded[normal]=nil
    local state=f.session();local allocated=#f.materials
    f.ready(state,3)
    assert(state.vision.materialSpec==fallback and #f.materials-allocated==1)
    vision.restore(state)
    f.loaded[normal]=neutral;f.loaded[fallback.path]=nil
    print('PASS compensated dependency fallback: missing VT normal selects coherent glTF material before primary allocation')
end

do
    local state,post,_,camera,other=f.session()
    local original=enrichExposure(post,0);local otherOriginal=enrichExposure(other.PostProcessSettings,1)
    local rows={};local allocated=#f.materials
    for _=1,12 do
        local mesh,source=f.addActor(state,{slots=5})
        for slot=0,4 do name(source[slot],paths[slot+1])end
        rows[#rows+1]={mesh=mesh,source=source}
    end
    f.ready(state,3);f.run(state,80,1)
    local g=state.vision;local materials=shared(g)
    assert(g.materialSpec==asset and #f.materials-allocated==4,'sixty slots must share four compensated MIDs')
    for _,row in ipairs(rows)do
        for slot=0,4 do
            local tier=tiers[slot+1]
            assert(row.mesh.slots[slot]==g.surfaceMaterials[tier]);parameters(row.mesh.slots[slot],tier,false)
        end
    end
    exposureMatches(post,original);exposureMatches(other.PostProcessSettings,otherOriginal)
    assert(camera.PostProcessBlendWeight==1 and other.PostProcessBlendWeight==.9)
    f.ready(state,9)
    for _,tier in ipairs({'skin','clothing','gear','metal'})do parameters(g.surfaceMaterials[tier],tier,true)end
    exposureMatches(post,original);exposureMatches(other.PostProcessSettings,otherOriginal)
    f.ready(state,2);restored(rows);quenched(materials);exposureMatches(post,original,true)
    f.ready(state,3);f.run(state,80,3)
    assert(#f.materials-allocated==4,'returning thermal reuses all shared instances')
    local latest=f.object({BlendMode=0});name(latest,paths[2])
    rows[1].mesh.slots[2]=latest;rows[1].source[2]=latest
    f.run(state,80,5);parameters(rows[1].mesh.slots[2],'clothing',false)
    local report=vision.restore(state)
    assert(report.materialsQuenched==4 and report.quenchFailures==0 and report.slotsUnrestored==0)
    restored(rows);quenched(materials);exposureMatches(post,original);exposureMatches(other.PostProcessSettings,otherOriginal)
    assert(camera.PostProcessBlendWeight==.37 and other.PostProcessBlendWeight==.9 and #post.WeightedBlendables.Array==1)
    print('PASS compensated shared contract: 60 classified slots, four normalized heat targets, same-hue Fusion, VT/alpha/neutral controls, unchanged automatic/local exposure, reuse and latest-original restoration')
end

do
    local state,post=f.session();local original=enrichExposure(post,1)
    local mesh,source=f.addActor(state,{slots=4})
    for slot=0,3 do name(source[slot],paths[slot+1])end
    local setter=mesh.SetMaterial;local made=0;local locals={};local allocated=#f.materials
    function mesh:SetMaterial(slot,material)
        if state.vision then
            for _,candidate in pairs(state.vision.surfaceMaterials or {})do if material==candidate then return end end
        end
        setter(self,slot,material)
    end
    function mesh:CreateDynamicMaterialInstance(slot,parent,key)
        assert(parent==f.loaded[asset.path],'component MID must use the cooked parent directly')
        made=made+1
        local material=f.materialLibrary:CreateDynamicMaterialInstance(f.world,parent,key,0)
        locals[slot]=material;self.slots[slot]=material;return material
    end
    f.ready(state,3);f.run(state,80,1)
    local g=state.vision;local materials=shared(g)
    assert(g.materialSpec==asset and made==4 and g.targetMIDCount==4 and #f.materials-allocated==8)
    for slot=0,3 do
        assert(mesh.slots[slot]==locals[slot]);parameters(locals[slot],tiers[slot+1],false)
        materials[#materials+1]=locals[slot]
    end
    f.ready(state,9)
    for slot=0,3 do parameters(locals[slot],tiers[slot+1],true)end
    exposureMatches(post,original)
    f.ready(state,2);restored({{mesh=mesh,source=source}});quenched(materials)
    local latest=f.object({BlendMode=0});name(latest,paths[4]);mesh.slots[0]=latest;source[0]=latest
    f.ready(state,3);f.run(state,80,3)
    assert(made==4 and #f.materials-allocated==8 and mesh.slots[0]==locals[0])
    parameters(locals[0],'metal',false)
    local report=vision.restore(state)
    assert(report.materialsQuenched==8 and report.quenchFailures==0 and report.slotsUnrestored==0)
    restored({{mesh=mesh,source=source}});quenched(materials);exposureMatches(post,original)
    print('PASS compensated component fallback: all parameters/textures configure, four local MIDs retier and reuse, all eight emitters quench and original slots/exposure restore')
end
do
    -- A vector readback that loses opaque alpha must fail activation even
    -- when RGB matches. Do not leave the newly allocated emitter alive.
    local create=f.materialLibrary.CreateDynamicMaterialInstance
    local rejected
    function f.materialLibrary:CreateDynamicMaterialInstance(...)
        local material=create(self,...);rejected=material
        local getter=material.K2_GetVectorParameterValue
        function material:K2_GetVectorParameterValue(key)
            local value=getter(self,key)
            if key=='Tint_channelR' and value then return {R=value.R,G=value.G,B=value.B,A=0}end
            return value
        end
        return material
    end
    local state,post=f.session();local original=enrichExposure(post,0)
    assert(vision.apply(state,3,f.log));f.run(state,5)
    f.materialLibrary.CreateDynamicMaterialInstance=create
    assert(not state.vision and rejected and rejected.parameters.EmissiveMult==0,
        'unsafe mask-alpha readback must roll back and quench the private emitter')
    exposureMatches(post,original);assert(#post.WeightedBlendables.Array==1)
    print('PASS compensated alpha readback rejection: activation rolls back, private emission quenches and world exposure remains exact')
end
print('PASS inverse-exposure algebra and runtime API contracts only; final lighting, temporal/local exposure, VT residency and tone-mapped pixels remain unverified')
