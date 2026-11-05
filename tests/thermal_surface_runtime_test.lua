ZONEFPV_VISION_FIXTURE_ONLY=true
local f=dofile('tests/vision_test.lua')
ZONEFPV_VISION_FIXTURE_ONLY=nil
local vision=f.vision
local function name(material,path)
    function material:GetFullName()return 'MaterialInstanceConstant '..path end
end

do
    local state,post,original,camera,other=f.session()
    post.AutoExposureBiasCurve=f.object();original.AutoExposureBiasCurve=post.AutoExposureBiasCurve
    post.LocalExposureHighlightContrastCurve=f.object();original.LocalExposureHighlightContrastCurve=post.LocalExposureHighlightContrastCurve
    post.LocalExposureShadowContrastCurve=f.object();original.LocalExposureShadowContrastCurve=post.LocalExposureShadowContrastCurve
    f.ready(state,3)
    for _,key in ipairs({'AutoExposureMethod','AutoExposureApplyPhysicalCameraExposure','AutoExposureBiasCurve','AutoExposureBias',
        'LocalExposureMethod','LocalExposureHighlightContrastScale','LocalExposureShadowContrastScale',
        'LocalExposureDetailStrength','LocalExposureBlurredLuminanceBlend','LocalExposureMiddleGreyBias',
        'LocalExposureHighlightContrastCurve','LocalExposureShadowContrastCurve'})do
        assert(post[key]==original[key]and post['bOverride_'..key]==original['bOverride_'..key],
            'thermal sensors must preserve scene exposure and adaptation rather than darkening the surroundings: '..key)
    end
    assert(other.PostProcessSettings.AutoExposureBias==.75 and other.PostProcessBlendWeight==.9,
        'the character camera must not inherit the FPV thermal exposure')
    f.ready(state,2)
    for _,key in ipairs({'AutoExposureMethod','AutoExposureApplyPhysicalCameraExposure','AutoExposureBiasCurve',
        'LocalExposureMethod','LocalExposureHighlightContrastScale','LocalExposureShadowContrastScale',
        'LocalExposureDetailStrength','LocalExposureBlurredLuminanceBlend','LocalExposureMiddleGreyBias',
        'LocalExposureHighlightContrastCurve','LocalExposureShadowContrastCurve'})do
        assert(post[key]==original[key]and post['bOverride_'..key]==original['bOverride_'..key],
            'passive sensors must restore original automatic/physical exposure settings')
    end
    f.ready(state,3);vision.restore(state)
    for _,key in ipairs({'AutoExposureMethod','AutoExposureApplyPhysicalCameraExposure','AutoExposureBiasCurve','AutoExposureBias',
        'LocalExposureMethod','LocalExposureHighlightContrastScale','LocalExposureShadowContrastScale',
        'LocalExposureDetailStrength','LocalExposureBlurredLuminanceBlend','LocalExposureMiddleGreyBias',
        'LocalExposureHighlightContrastCurve','LocalExposureShadowContrastCurve'})do
        assert(post[key]==original[key]and post['bOverride_'..key]==original['bOverride_'..key],
            'sensor exit must restore exact original exposure and override flags')
    end
    assert(camera.PostProcessBlendWeight==.37 and #post.WeightedBlendables.Array==1)
    print('PASS thermal camera preserves original automatic/physical/local exposure and curves; passive brightening resets on thermal return and exact original fields restore on exit')
end
local paths={
    '/Game/characters/materials/generic/MI_HumanSkin',
    '/Game/characters/materials/cloth/MI_uniform_cloth',
    '/Game/characters/materials/equipment/MI_helmet',
    '/Game/characters/materials/metal/MI_steel',
    '/Game/characters/materials/ful/MI_ful_sta_01_a',
}
local tiers={'skin','clothing','gear','metal','clothing'}

do
    local state,post=f.session();local rows={}
    local allocated=#f.materials
    for _=1,12 do
        local mesh,source=f.addActor(state,{slots=5})
        for slot=0,4 do name(source[slot],paths[slot+1])end
        rows[#rows+1]={mesh=mesh,source=source}
    end
    f.ready(state,3);f.run(state,80,1)
    local g=state.vision
    assert(#f.materials-allocated==4,'twelve NPCs must reuse exactly four shared surface instances')
    for _,row in ipairs(rows)do
        for slot=0,4 do
            local material=row.mesh.slots[slot];local tier=tiers[slot+1]
            assert(material==g.surfaceMaterials[tier],'actual mesh slot must use its surface tier')
            local rgb=material.parameters.BaseColorFactor
            assert(rgb.R==vision.TARGET_LEVELS[tier]and rgb.R==rgb.G and rgb.R==rgb.B,
                'skin, clothing and accessories must be flat shades of the same monochrome hue')
            assert(material.parameters.BaseColorTexture==f.loaded[vision.assets.silhouette.white_texture])
        end
    end
    assert(vision.TARGET_LEVELS.skin>vision.TARGET_LEVELS.clothing
        and vision.TARGET_LEVELS.clothing>vision.TARGET_LEVELS.gear
        and vision.TARGET_LEVELS.gear>vision.TARGET_LEVELS.metal)
    f.ready(state,9)
    for tier,material in pairs(g.surfaceMaterials)do
        local rgb=material.parameters.BaseColorFactor
        assert(rgb.R==vision.TARGET_LEVELS[tier]and rgb.G/rgb.R==1/16 and rgb.B/rgb.R==1/4096,
            'Fusion surface tiers must preserve one shared hue at different radiance')
    end
    local before=#f.materials
    f.ready(state,2)
    for _,row in ipairs(rows)do for slot,original in pairs(row.source)do assert(row.mesh.slots[slot]==original)end end
    for _,material in pairs(g.surfaceMaterials)do assert(material.parameters.BaseColorFactor.R==0)end
    f.ready(state,3);f.run(state,80,3)
    assert(#f.materials==before,'passive/thermal switches must reuse the four existing surface instances')
    local report=vision.restore(state)
    assert(report.materialsQuenched==4 and report.quenchFailures==0)
    for _,row in ipairs(rows)do for slot,original in pairs(row.source)do assert(row.mesh.slots[slot]==original)end end
    assert(#post.WeightedBlendables.Array==1)
    print('PASS layered thermal runtime:60 slots across12NPCs use4shared flat skin/outfit/gear/metal levels, consistent hue, bounded reuse and complete exit restoration')
end

do
    local state,post=f.session();local mesh,source=f.addActor(state,{slots=1})
    name(source[0],'/Game/accessories/MI_Glass_Frame')
    f.ready(state,3);f.run(state,20,1)
    assert(mesh.slots[0]==state.vision.surfaceMaterials.gear,
        'proved opaque accessory geometry must receive the cooler shared gear level')
    vision.restore(state);assert(mesh.slots[0]==source[0]and #post.WeightedBlendables.Array==1)
    print('PASS opaque accessory frames receive the cooler thermal gear level and restore their exact original')
end

do
    local state,post=f.session();local mesh,source=f.addActor(state,{slots=1})
    name(source[0],paths[1]);f.ready(state,3);f.run(state,20,1)
    local g=state.vision;local skin=g.surfaceMaterials.skin
    -- Keep the owned emitter assigned while passive mode safely quenches it.
    local set=mesh.SetMaterial
    function mesh:SetMaterial(slot,material)
        if material==source[0]then return end
        set(self,slot,material)
    end
    f.ready(state,2)
    assert(g.emissionSuspended and mesh.slots[0]==skin and skin.parameters.BaseColorFactor.R==0)
    local paint=skin.SetVectorParameterValue;local failed=false
    function skin:SetVectorParameterValue(key,value)
        paint(self,key,value)
        if not failed and value.R>0 then failed=true;error('native setter wrote then threw')end
    end
    local ok=vision.apply(state,9,f.log)
    assert(not ok and failed and not state.vision,
        'partially failed thermal activation must restore the sensor transaction, rather than resume a passive emitter')
    for _,material in pairs(g.surfaceMaterials)do assert(material.parameters.BaseColorFactor.R==0)end
    assert(#post.WeightedBlendables.Array==1)
    print('PASS failed repaint after passive quench shuts down every shared emitter even when its native setter wrote before throwing and outfit restoration is rejected')
end

do
    local state,post=f.session();local mesh,source=f.addActor(state,{slots=1})
    name(source[0],paths[1])
    local set=mesh.SetMaterial
    function mesh:SetMaterial(slot,material)
        if state.vision and material==state.vision.surfaceMaterials.skin then return end
        set(self,slot,material)
    end
    local made=0
    function mesh:CreateDynamicMaterialInstance(slot,parent,key)
        made=made+1
        local material=f.materialLibrary:CreateDynamicMaterialInstance(f.world,parent,key,0)
        self.slots[slot]=material;return material
    end
    f.ready(state,3);f.run(state,20,1)
    local g=state.vision;local localMID=mesh.slots[0]
    assert(made==1 and localMID~=g.surfaceMaterials.skin and localMID.parameters.BaseColorFactor.R==vision.TARGET_LEVELS.skin)
    f.ready(state,9)
    assert(localMID.parameters.BaseColorFactor.R==vision.TARGET_LEVELS.skin and localMID.parameters.BaseColorFactor.G==256)
    f.ready(state,2)
    local outfit=f.object({BlendMode=0});name(outfit,paths[2]);mesh.slots[0]=outfit
    f.ready(state,3);f.run(state,60,3)
    assert(made==1 and mesh.slots[0]==localMID and localMID.parameters.BaseColorFactor.R==vision.TARGET_LEVELS.clothing,
        'a cached component fallback must change tier after a real outfit replacement, without allocating again')
    local report=vision.restore(state)
    assert(mesh.slots[0]==outfit and localMID.parameters.BaseColorFactor.R==0
        and report.quenchFailures==0 and #post.WeightedBlendables.Array==1)
    print('PASS component-owned thermal fallback copies actual tier colour, follows mode/outfit changes, stays bounded and restores the latest outfit')
end
