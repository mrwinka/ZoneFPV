-- Verify the cooked lit material's runtime parameter contract. This fixture
-- cannot render native pixels or prove the final lighting/volume appearance.
ZONEFPV_VISION_FIXTURE_ONLY=true
local f=dofile('tests/vision_test.lua')
ZONEFPV_VISION_FIXTURE_ONLY=nil
local vision=f.vision
assert(not f.loaded[vision.assets.surface_compensated.path],
    'this test explicitly checks glTF fallback when the compensated parent is unavailable')
local lit=assert(vision.assets.surface_lit,'cooked lit surface specification is required')
assert(lit.path=='/InterchangeAssets/gltf/M_Default.M_Default' and lit.shaded==true
    and lit.default_lit==true and lit.opaque==true and lit.skeletal_usage==true and not lit.unlit)
assert(lit.color_parameter=='BaseColorFactor' and lit.emissive_parameter=='EmissiveFactor'
    and lit.intensity_parameter=='EmissiveStrength')
assert(lit.roughness_parameter=='RoughnessFactor' and lit.metallic_parameter=='MetallicFactor'
    and lit.normal_scale_parameter=='NormalScale')
assert(lit.neutral_normal=='/InterchangeAssets/gltf/Textures/T_Generic_N.T_Generic_N')
f.loaded[lit.path]=f.object({bUsedWithSkeletalMesh=true})
f.loaded[lit.neutral_normal]=f.object()
assert(f.loaded[lit.white_texture],'the verified opaque white texture must be available')

local tiers={'skin','clothing','gear','metal','clothing'}
local albedo={skin=.82,clothing=.50,gear=.28,metal=.12}
local fill={skin=.06,clothing=.018,gear=.007,metal=.003}
local paths={
    '/Game/characters/materials/generic/MI_HumanSkin',
    '/Game/characters/materials/cloth/MI_uniform_cloth',
    '/Game/characters/materials/equipment/MI_helmet',
    '/Game/characters/materials/metal/MI_steel',
    '/Game/characters/materials/ful/MI_ful_sta_01_a',
}
local function name(material,path)
    function material:GetFullName()return 'MaterialInstanceConstant '..path end
end
local function close(actual,expected,why)
    assert(type(actual)=='number' and math.abs(actual-expected)<1e-10,why)
end
local function colour(actual,level,fusion,why)
    assert(actual and actual.A==1,why..' requires an opaque RGBA value')
    close(actual.R,level,why..' red level')
    close(actual.G,level*(fusion and 1/16 or 1),why..' green level')
    close(actual.B,level*(fusion and 1/4096 or 1),why..' blue level')
end
local function parameters(material,tier,fusion)
    local p=material.parameters
    colour(p.BaseColorFactor,albedo[tier],fusion,tier..' diffuse response')
    colour(p.EmissiveFactor,fill[tier],fusion,tier..' low emissive fill')
    assert(p.EmissiveStrength==1 and p.MetallicFactor==0 and p.RoughnessFactor==.9
        and p.NormalScale==1,'lit tiers require verified diffuse PBR scalar settings')
    assert(p.BaseColorTexture==f.loaded[lit.white_texture]
        and p.EmissiveTexture==f.loaded[lit.white_texture]
        and p.NormalTexture==f.loaded[lit.neutral_normal],
        'every lit tier requires opaque white colour/emission maps and the neutral tangent normal')
end
local function exposureSnapshot(post)
    local result={}
    for key,value in pairs(post)do
        if key:find('AutoExposure',1,true) or key:find('LocalExposure',1,true)then
            result[key]=value
        end
    end
    return result
end
local function exposureMatches(post,expected,passive)
    local actual=exposureSnapshot(post)
    for key,value in pairs(expected)do
        if not passive or (key~='AutoExposureBias' and key~='bOverride_AutoExposureBias')then
            assert(actual[key]==value,'lit thermal must retain original exposure field '..key)
        end
    end
    for key in pairs(actual)do
        assert(expected[key]~=nil,'lit thermal may not introduce an exposure override: '..key)
    end
    assert(post.AutoExposureMethod~=2,'lit thermal must not require fixed manual exposure')
end
local function enrichExposure(post,method)
    post.AutoExposureMethod=method;post.bOverride_AutoExposureMethod=false
    post.AutoExposureBiasCurve=f.object();post.bOverride_AutoExposureBiasCurve=true
    post.AutoExposureMeterMask=f.object();post.bOverride_AutoExposureMeterMask=false
    post.LocalExposureHighlightContrastCurve=f.object();post.bOverride_LocalExposureHighlightContrastCurve=true
    post.LocalExposureShadowContrastCurve=f.object();post.bOverride_LocalExposureShadowContrastCurve=false
    for key,value in pairs({AutoExposureMinBrightness=-6,AutoExposureMaxBrightness=10,
        AutoExposureSpeedUp=3,AutoExposureSpeedDown=1,AutoExposureLowPercent=10,
        AutoExposureHighPercent=90,LocalExposureHighlightThreshold=.8,LocalExposureShadowThreshold=.3})do
        post[key]=value;post['bOverride_'..key]=false
    end
    return exposureSnapshot(post)
end
local function originalsRestored(rows)
    for _,row in ipairs(rows)do
        for slot,original in pairs(row.source)do
            assert(row.mesh.slots[slot]==original,'lit sensor must restore the latest original slot material')
        end
    end
end
local function quenched(materials)
    for _,material in ipairs(materials)do
        assert(material.parameters.EmissiveStrength==0,
            'every private lit emitter must shut down its emission strength')
    end
end
local function collectShared(g)
    local result={}
    for _,tier in ipairs({'skin','clothing','gear','metal'})do
        result[#result+1]=assert(g.surfaceMaterials[tier],'all four shared lit tiers must exist')
    end
    return result
end
for tier,value in pairs(albedo)do
    assert(vision.LIT_ALBEDO[tier]==value and vision.LIT_FILL[tier]==fill[tier])
    assert(fill[tier]<value*.1,'emissive fill must remain small relative to the diffuse input')
end

do
    local state,post,_,camera,other=f.session()
    local exposure=enrichExposure(post,0)
    local otherExposure=enrichExposure(other.PostProcessSettings,1)
    local otherWeight=other.PostProcessBlendWeight
    local rows={};local allocated=#f.materials
    for _=1,12 do
        local mesh,source=f.addActor(state,{slots=5})
        for slot=0,4 do name(source[slot],paths[slot+1])end
        rows[#rows+1]={mesh=mesh,source=source}
    end
    f.ready(state,3);f.run(state,80,1)
    local g=state.vision
    assert(g.materialSpec==lit,'the available cooked DefaultLit parent must take priority')
    assert(#f.materials-allocated==4,'sixty NPC slots must reuse exactly four shared lit instances')
    local shared=collectShared(g)
    for _,row in ipairs(rows)do
        for slot=0,4 do
            local tier=tiers[slot+1]
            assert(row.mesh.slots[slot]==g.surfaceMaterials[tier],
                'the actual NPC slot must receive its classified shared lit tier')
            parameters(row.mesh.slots[slot],tier,false)
        end
    end
    exposureMatches(post,exposure)
    exposureMatches(other.PostProcessSettings,otherExposure)
    assert(other.PostProcessBlendWeight==otherWeight,'another camera must retain its blend weight')

    f.ready(state,9)
    for _,tier in ipairs({'skin','clothing','gear','metal'})do
        parameters(g.surfaceMaterials[tier],tier,true)
    end
    for _,row in ipairs(rows)do
        for slot=0,4 do assert(row.mesh.slots[slot]==g.surfaceMaterials[tiers[slot+1]])end
    end
    exposureMatches(post,exposure)
    exposureMatches(other.PostProcessSettings,otherExposure)
    f.ready(state,2)
    originalsRestored(rows);quenched(shared)
    exposureMatches(post,exposure,true)
    f.ready(state,3);f.run(state,80,3)
    assert(#f.materials-allocated==4,'passive/thermal return must reuse the same four lit instances')
    exposureMatches(post,exposure)
    for _,tier in ipairs({'skin','clothing','gear','metal'})do parameters(g.surfaceMaterials[tier],tier,false)end

    local latest=f.object({BlendMode=0});name(latest,paths[2])
    rows[1].mesh.slots[2]=latest;rows[1].source[2]=latest
    f.run(state,80,5)
    assert(rows[1].mesh.slots[2]==g.surfaceMaterials.clothing,
        'a live outfit replacement must update its lit tier and retain the new original')
    assert(#f.materials-allocated==4,'outfit repair must not allocate additional lit instances')
    local report=vision.restore(state)
    assert(report.materialsQuenched==4 and report.quenchFailures==0 and report.slotsUnrestored==0)
    originalsRestored(rows);quenched(shared)
    exposureMatches(post,exposure)
    exposureMatches(other.PostProcessSettings,otherExposure)
    assert(camera.PostProcessBlendWeight==.37 and other.PostProcessBlendWeight==otherWeight
        and #post.WeightedBlendables.Array==1)
    print('PASS lit material contract: 60 slots across 12 NPCs reuse 4 diffuse tiers with low same-hue emission, coherent PBR/texture parameters, preserved automatic/local exposure and exact latest-outfit restoration')
end

do
    local state,post=f.session()
    local exposure=enrichExposure(post,1)
    local mesh,source=f.addActor(state,{slots=4})
    for slot=0,3 do name(source[slot],paths[slot+1])end
    local setter=mesh.SetMaterial;local made=0;local locals={};local allocated=#f.materials
    function mesh:SetMaterial(slot,material)
        if state.vision then
            for _,shared in pairs(state.vision.surfaceMaterials or {})do
                if material==shared then return end
            end
        end
        setter(self,slot,material)
    end
    function mesh:CreateDynamicMaterialInstance(slot,parent,key)
        assert(parent==f.loaded[lit.path],
            'component fallback must use the cooked DefaultLit parent, never another MID')
        made=made+1
        local material=f.materialLibrary:CreateDynamicMaterialInstance(f.world,parent,key,0)
        locals[slot]=material;self.slots[slot]=material;return material
    end
    f.ready(state,3);f.run(state,80,1)
    local g=state.vision;local all=collectShared(g)
    assert(g.materialSpec==lit and made==4 and g.targetMIDCount==4 and g.stats.localMIDs==4)
    assert(#f.materials-allocated==8,'four rejected shared assignments permit only four component fallbacks')
    for slot=0,3 do
        assert(mesh.slots[slot]==locals[slot] and mesh.slots[slot]~=g.surfaceMaterials[tiers[slot+1]])
        parameters(mesh.slots[slot],tiers[slot+1],false)
        all[#all+1]=locals[slot]
    end
    exposureMatches(post,exposure)
    f.ready(state,9)
    for slot=0,3 do parameters(mesh.slots[slot],tiers[slot+1],true)end
    exposureMatches(post,exposure)
    f.ready(state,2)
    originalsRestored({{mesh=mesh,source=source}});quenched(all)

    local latest=f.object({BlendMode=0});name(latest,paths[4])
    mesh.slots[0]=latest;source[0]=latest
    f.ready(state,3);f.run(state,80,3)
    assert(made==4 and #f.materials-allocated==8 and mesh.slots[0]==locals[0],
        'returning thermal must reuse the component MID after a real outfit tier change')
    parameters(locals[0],'metal',false)
    for slot=1,3 do parameters(mesh.slots[slot],tiers[slot+1],false)end
    exposureMatches(post,exposure)
    local report=vision.restore(state)
    assert(report.materialsQuenched==8 and report.quenchFailures==0 and report.slotsUnrestored==0)
    originalsRestored({{mesh=mesh,source=source}});quenched(all)
    exposureMatches(post,exposure)
    assert(#post.WeightedBlendables.Array==1)
    print('PASS lit component fallback contract: all diffuse/emission/scalar/texture parameters copy, Fusion retains 1:1/16:1/4096 hue, cached MIDs retier without growth and all 8 emitters quench before exact restoration')
end
print('PASS runtime material/exposure contracts only; native lighting, shader math and final volume appearance require in-game verification')
