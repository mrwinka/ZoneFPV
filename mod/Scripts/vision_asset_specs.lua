-- Installed-game assets inspected with retoc; no generated material/shader.
-- Reproducible binary evidence: build/v9-vision-asset-proof.py.
local M={}

-- Shipped DefaultLit cloth permutation with emission, diffuse tint and inverse
-- eye-adaptation already compiled. DXIL A/B proves RGB emission / exposure;
-- no runtime static-switch edits or shader compilation are required.
-- Proof: build/thermal-material-diagnosis/compensated-cloth-audit.json.
local vt='/Game/_Stalker_2/textures/Swatches_parallax/'
local cloth='__MI_PBR_Cloth_generated_e18edda276bf279c1410e03948b76937'
M.surface_compensated={
    path='/Game/_Stalker_2/Materials/NewShaders/MasterMaterial/Instance/'..cloth..'.'..cloth,
    color_parameter='Tint_channelR',emissive_parameter='EmissiveColor',intensity_parameter='EmissiveMult',
    shaded=true,exposure_compensated=true,default_lit=true,skeletal_usage=true,masked=true,
    scalar_parameters={EmissiveMult=1,EmissivePower=1,Metallic_intensity=0,Roughness_Intensity=1,AO_Intensity=1,
        -- Unit falloff brightness removes its angular brightness multiplier.
        -- Zero water gradient stops the compiled custom-data wetness mask.
        Falloff_Brightness=1,['WaterLineGradient_(SETUP)']=0},
    vector_parameters={
        ['Surface_Type_BaseColor_MinDark_(SETUP_ONLY)']={R=1,G=1,B=1,A=1},
        ['Surface_Type_Normals_Smooth_(SETUP_ONLY)']={R=1,G=1,B=1,A=1},
        ['Surface_Type_Saturation_Max_(SETUP_ONLY)']={R=0,G=0,B=0,A=0},
    },
    -- This shader samples virtual textures. Non-VT glTF swatches are invalid
    -- substitutes. Opaque white alpha makes its squared emission mask one.
    texture_bindings={Diffuse_VT=vt..'T_white_VT.T_white_VT',TintMask_VT=vt..'T_white_VT.T_white_VT',
        RMAE_VT=vt..'T_white_VT.T_white_VT',Normal_VT=vt..'T_normal_VT.T_normal_VT'},
}

-- Cooked opaque DefaultLit skeletal material. Neutral normal texture keeps
-- the mesh's geometry shading; matte diffuse colour and a small emissive
-- floor preserve volume without the former HDR unlit cutout appearance.
-- Proof: build/thermal-material-diagnosis/material-audit.json.
M.surface_lit={
    path='/InterchangeAssets/gltf/M_Default.M_Default',
    color_parameter='BaseColorFactor',emissive_parameter='EmissiveFactor',
    intensity_parameter='EmissiveStrength',shaded=true,
    roughness_parameter='RoughnessFactor',metallic_parameter='MetallicFactor',normal_scale_parameter='NormalScale',
    texture_parameter='BaseColorTexture',emissive_texture_parameter='EmissiveTexture',normal_parameter='NormalTexture',
    white_texture='/InterchangeAssets/gltf/Textures/T_White_srgb.T_White_srgb',
    neutral_normal='/InterchangeAssets/gltf/Textures/T_Generic_N.T_Generic_N',
    skeletal_usage=true,opaque=true,default_lit=true,
}

-- The InterchangeAssets plugin package is cooked in pakchunk0-Windows.
-- UMaterial serialized schema proves Opaque + Unlit + SkeletalMesh usage.
-- White default texture allows the RGBA factor to color the entire mesh;
-- the normal mesh depth test keeps solid walls in front of the silhouette.
M.silhouette={
    path='/InterchangeAssets/gltf/M_Unlit.M_Unlit',
    color_parameter='BaseColorFactor',
    texture_parameter='BaseColorTexture',
    white_texture='/InterchangeAssets/gltf/Textures/T_White_srgb.T_White_srgb',
    alpha_parameter='AlphaCutoff',
    skeletal_usage=true,unlit=true,opaque=true,
}

-- This game-owned emitter is a secondary option if a plugin mount is absent.
-- Its cooked SkeletalMesh usage and opaque blend are also explicitly proven.
-- Hue is controlled by a scalar, so it is not an arbitrary RGB material.
-- Uniform emissive surface with cooked SkeletalMesh usage. Its filter map is
-- replaced with verified opaque white, making UVs independent of the outfit.
-- Unlike the coils emitter it has explicit RGB and luminance controls.
M.uniform_emissive={
    path='/DatasmithContent/Materials/StdEmissive/M_StdEmissive.M_StdEmissive',
    color_parameter='LuminanceFilter',
    intensity_parameter='LuminanceAmount',
    texture_parameter='LuminanceFilterMap',
    white_texture='/InterchangeAssets/gltf/Textures/T_White_srgb.T_White_srgb',
    unit_color=true,skeletal_usage=true,masked=true,
}

M.emissive_fallback={
    path='/Game/_Stalker_2/Materials/M_korshunov_coils_emissive.M_korshunov_coils_emissive',
    heat_parameter='CoilsHeatValue',
    intensity_parameter='Korshunov_EmissiveMult',
    skeletal_usage=true,opaque=true,
}

M.nightvision={
    path='/Game/_Stalker_2/Materials/PostProcess/NVG/PPI_NVG_03.PPI_NVG_03',
    white_phosphor_path='/Game/_Stalker_2/Materials/PostProcess/NVG/PPI_NVG_03_WP.PPI_NVG_03_WP',
    intensity_parameter='NVG Intensity',
    color_parameter='NVG Color',
    brightness_parameter='Final Brightness',
    gamma_parameter='Color Gamma',
    noise_parameter='Noise Intensity',
    -- Native NVG additionally reads MPC_PostProcess activation/feedback.
    -- Camera-local exposure and grading must provide a usable image even
    -- when the player-owned MPC activation marker keeps this effect idle.
    activation_collection='/Game/_Stalker_2/Materials/MPC/MPC_PostProcess.MPC_PostProcess',
    activation_parameter='NVGActivationMarker',
}

return M
