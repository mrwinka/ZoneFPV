cbuffer ValidationInputs : register(b0)
{
    float4 InputSceneColor;
    float4 InputWorldNormal;
    float4 InputSceneDepth;
    float4 InputCustomDepth;
    float4 InputCustomStencil;
    float4 InputSurfaceBaseColor;
    float4 InputSurfaceRoughness;
    float4 InputSurfaceMetallic;
    float4 InputSurfaceAO;
    float4 InputSurfaceModel;
    float4 InputCameraVector;
    float4 InputModeStencilVolume;
    float4 InputWorldLevels;
};
float3 Composite(float4 SceneColor, float4 WorldNormal,
    float4 SceneDepth, float4 CustomDepth, float4 CustomStencil,
    float4 SurfaceBaseColor, float4 SurfaceRoughness, float4 SurfaceMetallic,
    float4 SurfaceAO, float4 SurfaceModel,
    float3 CameraVector, float ThermalMode, float StencilID, float VolumeStrength,
    float WorldFloor, float WorldCeiling)
{
// Body of a UE5.5 MaterialExpressionCustom, CMOT_FLOAT3.
// Every SceneTexture is connected through a real material expression so UE
// tracks the GBuffer/depth dependencies and supplies the correct UV mapping.
// After-tonemap output is authored for the SDR display path. HDR output-device
// transfer functions and temporal-upscaler edge alignment require live QA.
// Component tags select a coarse surface class, not a flat output color.
// Original material data supplies bounded per-pixel apparent-temperature detail.
// This is an art-directed sensor model, not measured physical temperature.
// Original surface materials, including masked silhouettes, remain unchanged.
struct ZoneFPVThermalFunctions
{
    float3 Segment(float t, float4 a, float4 b)
    {
        return lerp(a.yzw, b.yzw, saturate((t - a.x) / max(b.x - a.x, 0.00001)));
    }

    float3 Ramp(float t, float4 a, float4 b, float4 c, float4 d,
                float4 e, float4 f, float4 g, float4 h)
    {
        if (t <= b.x) return Segment(t, a, b);
        if (t <= c.x) return Segment(t, b, c);
        if (t <= d.x) return Segment(t, c, d);
        if (t <= e.x) return Segment(t, d, e);
        if (t <= f.x) return Segment(t, e, f);
        if (t <= g.x) return Segment(t, f, g);
        return Segment(t, g, h);
    }

    float3 Palette(float heat, int mode)
    {
        if (mode == 3) return heat.xxx;
        if (mode == 4) return (1.0 - heat).xxx;
        if (mode == 5)
            return Ramp(heat, float4(0,.02,0,.25), float4(.18,.12,0,.65),
                float4(.35,0,.7,.9), float4(.5,.1,.8,.15), float4(.65,1,.95,0),
                float4(.8,1,.2,0), float4(.92,.95,.15,.65), float4(1,1,.95,.98));
        if (mode == 6)
            return Ramp(heat, float4(0,0,0,.04), float4(.22,.18,0,.4),
                float4(.4,.58,0,.5), float4(.6,.95,.08,.18), float4(.78,1,.48,0),
                float4(.92,1,.92,.12), float4(1,1,1,.93), float4(1,1,1,.93));
        if (mode == 7)
            return Ramp(heat, float4(0,.01,.05,.18), float4(.18,0,.48,.6),
                float4(.38,.16,.1,.25), float4(.5,.55,0,.12), float4(.72,1,.08,0),
                float4(.88,1,.66,.12), float4(1,1,1,.87), float4(1,1,1,.87));
        if (mode == 8)
            return Ramp(heat, float4(0,.03,.03,.03), float4(.68,.58,.58,.58),
                float4(.73,.75,.27,.05), float4(.83,1,.65,.12), float4(.94,1,.96,.52),
                float4(1,1,1,.98), float4(1,1,1,.98), float4(1,1,1,.98));
        if (mode == 9)
            return Ramp(heat, float4(0,.15,.01,0), float4(.4,.6,.04,0),
                float4(.65,1,.22,0), float4(.9,1,.82,.12), float4(1,1,.98,.75),
                float4(1,1,.98,.75), float4(1,1,.98,.75), float4(1,1,.98,.75));
        if (mode == 11)
            return Ramp(heat, float4(0,.03,.03,.03), float4(.67,.4,.4,.4),
                float4(.76,.6,.08,.02), float4(.88,1,.06,.01), float4(1,1,.18,.04),
                float4(1,1,.18,.04), float4(1,1,.18,.04), float4(1,1,.18,.04));
        if (mode == 13)
            return Ramp(heat, float4(0,.015,.04,.12), float4(.45,.05,.28,.55),
                float4(.72,.18,.58,.85), float4(1,.94,.99,1), float4(1,.94,.99,1),
                float4(1,.94,.99,1), float4(1,.94,.99,1), float4(1,.94,.99,1));
        if (mode == 14)
            return Ramp(heat, float4(0,.05,.025,.01), float4(.45,.36,.2,.07),
                float4(.72,.7,.45,.2), float4(1,1,.89,.68), float4(1,1,.89,.68),
                float4(1,1,.89,.68), float4(1,1,.89,.68), float4(1,1,.89,.68));
        // Mode 15 is the last supported mode; unsupported IDs bypass below.
        return Ramp(heat, float4(0,.005,.035,.005), float4(.45,.02,.28,.04),
            float4(.72,.06,.62,.12), float4(1,.67,1,.72), float4(1,.67,1,.72),
            float4(1,.67,1,.72), float4(1,.67,1,.72), float4(1,.67,1,.72));
    }
};

// Never feed NaN to clamp, or an unbounded finite float to an integer cast.
// An invalid uniform transaction bypasses the pass with the original RGB.
if (!isfinite(ThermalMode) || !isfinite(StencilID) || !isfinite(VolumeStrength)
    || !isfinite(WorldFloor) || !isfinite(WorldCeiling)) return SceneColor.rgb;
if (ThermalMode < 2.5 || ThermalMode >= 15.5) return SceneColor.rgb;
int mode = (int)floor(ThermalMode + 0.5);
bool supported = (mode >= 3 && mode <= 9) || mode == 11 || (mode >= 13 && mode <= 15);
// Ordinary/night-vision/unknown IDs must never silently become thermal.
if (!supported) return SceneColor.rgb;

float3 scene = saturate(SceneColor.rgb);
float luma = dot(scene, float3(.2126, .7152, .0722));
float worldGrey = lerp(clamp(WorldFloor, .02, .25), clamp(WorldCeiling, .3, .65), pow(luma, 1.05));
// Visible bright radiance is a sensor highlight proxy, not fire identification.
// It also responds to lamps and bright walls; current inputs contain no heat.
float radiance = smoothstep(.65, .98, luma);
if (mode == 4) worldGrey = 1.0 - worldGrey;
float3 world = mode == 9 ? SceneColor.rgb : worldGrey.xxx;
ZoneFPVThermalFunctions thermal;
// Bright visible radiance must follow the selected palette too. This proxy
// also catches lamps/bright walls; it is not a fire/physical-heat classifier.
if (mode != 9) world = lerp(world, thermal.Palette(.94, mode), .85 * radiance);

// Original NPC materials remain untouched. The guarded component lease owns
// one of four temperature tags; original CustomDepth keeps its opacity mask.
// This contract does not distinguish a foreign visible producer using the same
// tags. Depth matching rejects occluded surfaces, not stencil-ID collisions.
if (!isfinite(SceneDepth.r) || !isfinite(CustomDepth.r)
    || !isfinite(CustomStencil.r)) return mode == 15 ? float3(0,0,0) : world;
int stencilID = 0;
if (StencilID >= .5 && StencilID < 255.5) stencilID = (int)floor(StencilID + .5);
int tag = 0;
if (CustomStencil.r >= 240.5 && CustomStencil.r < 244.5)
    tag = (int)floor(CustomStencil.r + .5);
bool stencil = stencilID == 241 && tag >= 241 && tag <= 244
    && abs(CustomStencil.r - tag) < .25;
// Linear centimeters; keep the same strict visible-surface comparison.
float toleranceCm = .25 + max(SceneDepth.r, CustomDepth.r) * .00001;
bool visible = SceneDepth.r > 0 && CustomDepth.r > 0
    && abs(CustomDepth.r - SceneDepth.r) <= toleranceCm;
// Temporary mode15 measures signed linear view-depth differences in cm.
// This diagnostic does not change any normal-mode visibility acceptance.
if (mode == 15)
{
    if (!stencil) return float3(0,.65,.85); // cyan: no exact configured tag
    if (SceneDepth.r <= 0 || CustomDepth.r <= 0) return float3(0,0,0);
    float deltaCm = CustomDepth.r - SceneDepth.r;
    float magnitudeCm = abs(deltaCm);
    if (magnitudeCm <= .25) return float3(.1,.9,.15); // green: fixed +/-0.25cm
    if (deltaCm > 0)
    {
        // Tagged CustomDepth sample is farther than the visible SceneDepth.
        // This does not identify which component produced either sample.
        if (magnitudeCm <= 1) return float3(1,.85,0);  // yellow: (0.25,1]cm
        if (magnitudeCm <= 3) return float3(1,.35,0);  // orange: (1,3]cm
        if (magnitudeCm <= 10) return float3(1,0,0);   // red: (3,10]cm
        if (magnitudeCm <= 30) return float3(1,0,1);   // magenta: (10,30]cm
        return float3(1,1,1);                        // white: >30cm
    }
    // Tagged CustomDepth sample is nearer than the visible SceneDepth.
    if (magnitudeCm <= 1) return float3(0,.35,1);      // azure: [-1,-0.25)cm
    if (magnitudeCm <= 3) return float3(.05,.15,1);    // blue: [-3,-1)cm
    if (magnitudeCm <= 10) return float3(.35,.05,1);   // violet: [-10,-3)cm
    if (magnitudeCm <= 30) return float3(.6,.05,.8);   // purple: [-30,-10)cm
    return float3(.15,0,.4);                         // indigo: <-30cm
}
// Hair strands/cards can publish visible hair depth in front of the tagged
// skin shell. Restrict this source-only candidate to the actual visible Hair
// GBuffer model and skin tag; ordinary opaque/foliage/cloth occluders retain
// the strict comparison above. This does not identify the front producer or
// recover missing tags, non-Hair pixels, negative gaps or shells beyond30cm.
bool visibleHairShell = isfinite(SurfaceModel.r) && SurfaceModel.r == 7.0
    && tag == 241 && SceneDepth.r > 0 && CustomDepth.r > SceneDepth.r
    && CustomDepth.r - SceneDepth.r <= 30.0;
if (!stencil || (!visible && !visibleHairShell)) return world;

float3 n = WorldNormal.xyz;
float3 v = CameraVector.xyz;
float shape = .5;
float normalLengthSquared = dot(n,n);
float viewLengthSquared = dot(v,v);
if (all(isfinite(n)) && all(isfinite(v)) && isfinite(normalLengthSquared)
    && isfinite(viewLengthSquared) && normalLengthSquared > .00001 && viewLengthSquared > .00001)
{
    n = normalize(n); v = normalize(v);
    shape = .85 * saturate(dot(n,v)) + .15 * saturate(n.z * .5 + .5);
}
// Shading model alone does not identify exposed skin: clothing and gear also
// use Subsurface/Profile. Preserve the explicit semantic component class.
// SurfaceBaseColor is PPI_STORED_BASE_COLOR, before Profile/Eye's white/checker
// replacement in GBuffer.BaseColor. This preserves original material detail.
int surfaceModel = -1;
if (isfinite(SurfaceModel.r) && SurfaceModel.r >= -.5 && SurfaceModel.r < 12.5)
    surfaceModel = (int)floor(SurfaceModel.r + .5);
bool skin = tag == 241;
if (surfaceModel == 8) skin = false;
// Reserve display range for shape and texture rather than clipping a hot
// class to white. Cloth is warm throughout; exposed skin remains hottest.
float bodyHeat = skin ? .82 : tag == 243 ? .37 : tag == 244 ? .24 : .56;
float heatSpan = skin ? .13 : tag == 243 ? .18 : tag == 244 ? .12 : .24;
float3 albedo = all(isfinite(SurfaceBaseColor.rgb)) ? saturate(SurfaceBaseColor.rgb) : float3(.25, .25, .25);
float roughness = isfinite(SurfaceRoughness.r) ? saturate(SurfaceRoughness.r) : .65;
float metallic = isfinite(SurfaceMetallic.r) ? saturate(SurfaceMetallic.r) : 0.0;
float materialAO = isfinite(SurfaceAO.r) ? saturate(SurfaceAO.r) : 1.0;
// Metallic is an optical BRDF flag, not a surface temperature. Mixed body
// meshes can use it on coated fabric, straps and pads; it must never turn
// these pixels into a cold metal class. Explicit tag244 still selects metal.
// DefaultLit roughness and ClearCoat are not evidence of glass. Only the
// explicit Eye model receives this optical response; component tags still own
// masks/equipment. Translucent lenses are not universally classified here.
if (surfaceModel == 9) { bodyHeat = .32; heatSpan = .12; }
float surfaceLuma = dot(albedo, float3(.2126, .7152, .0722));
float textureDetail = .6 * (sqrt(surfaceLuma) - .5);
float roughnessDetail = .15 * (roughness - .65) - .04 * metallic;
float seamDetail = .5 * (materialAO - 1.0);
float volumeDetail = 2.4 * (clamp(VolumeStrength, 0.0, .25) / .25) * (shape - .5);
float detail = textureDetail + roughnessDetail + seamDetail + volumeDetail;
// Smooth compression retains gradients at either end. No flat class/optical
// cap erases detail or creates a white plateau; every palette shares the field.
float heat = clamp(bodyHeat + heatSpan * detail / (1.0 + abs(detail)), .04, .985);
float3 target = thermal.Palette(heat, mode);
return saturate(target);

}
float4 Main() : SV_Target0
{
    return float4(Composite(InputSceneColor, InputWorldNormal,
        InputSceneDepth, InputCustomDepth, InputCustomStencil,
        InputSurfaceBaseColor, InputSurfaceRoughness, InputSurfaceMetallic, InputSurfaceAO, InputSurfaceModel,
        InputCameraVector.xyz,
        InputModeStencilVolume.x, InputModeStencilVolume.y, InputModeStencilVolume.z,
        InputWorldLevels.x, InputWorldLevels.y),1);
}
