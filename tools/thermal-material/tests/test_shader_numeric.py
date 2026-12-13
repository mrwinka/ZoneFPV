"""Independent numerical oracles for the authored shader contract, CPU only."""
import importlib.util
import math
from pathlib import Path
import random
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('thermal_numeric', ROOT / 'numeric_reference.py')
ref = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ref)

SOURCE_CONTRACTS = {
    'white_hot': 'if(mode==3)returnheat.xxx;',
    'black_hot': 'if(mode==4)return(1.0-heat).xxx;',
    'fusion_raw_rgb': 'float3world=mode==9?SceneColor.rgb:worldGrey.xxx;',
    'stencil': 'boolstencil=stencilID==241&&tag>=241&&tag<=244&&abs(CustomStencil.r-tag)<.25;',
    'depth_tolerance': 'floattoleranceCm=.25+max(SceneDepth.r,CustomDepth.r)*.00001;',
    'visible_depth': 'boolvisible=SceneDepth.r>0&&CustomDepth.r>0&&abs(CustomDepth.r-SceneDepth.r)<=toleranceCm;',
    'hair_shell': 'boolvisibleHairShell=isfinite(SurfaceModel.r)&&SurfaceModel.r==7.0&&tag==241&&SceneDepth.r>0&&CustomDepth.r>SceneDepth.r&&CustomDepth.r-SceneDepth.r<=30.0;',
    'joint_mask': 'if(!stencil||(!visible&&!visibleHairShell))returnworld;',
    'normal_shape': 'shape=.85*saturate(dot(n,v))+.15*saturate(n.z*.5+.5);',
    'bounded_temperature': 'floatheat=clamp(bodyHeat+heatSpan*detail/(1.0+abs(detail)),.04,.985);',
    'material_detail': 'floattextureDetail=.6*(sqrt(surfaceLuma)-.5);',
    'graded_fire_targets': 'if(mode==8)paletteHeat=lerp(.74,.98,heat);',
    'red_hot_targets': 'if(mode==11)paletteHeat=lerp(.76,.98,heat);',
    'selected_temperature_palette': 'float3target=thermal.Palette(paletteHeat,mode);',
}
SOURCE_CONTRACT_MUTATIONS = {
    'stencil_and_to_or': ('stencil', '&&', '||'),
    'depth_absolute_difference_removed': ('visible_depth', 'abs(CustomDepth.r-SceneDepth.r)', '(CustomDepth.r-SceneDepth.r)'),
    'depth_comparison_bypassed': ('visible_depth', 'abs(CustomDepth.r-SceneDepth.r)<=toleranceCm', 'true'),
    'depth_mask_requirement_removed': ('joint_mask', '(!visible&&!visibleHairShell)', 'false'),
    'hair_model_requirement_removed': ('hair_shell', 'SurfaceModel.r==7.0', 'true'),
    'hair_skin_tag_requirement_removed': ('hair_shell', 'tag==241', 'true'),
    'hair_gap_widened': ('hair_shell', '<=30.0', '<=100.0'),
    'hair_positive_gap_requirement_removed': ('hair_shell', 'CustomDepth.r>SceneDepth.r', 'true'),
    'fusion_original_rgb_lost': ('fusion_raw_rgb', 'SceneColor.rgb', 'scene'),
    'normal_shape_weight_changed': ('normal_shape', '.85*', '.0*'),
}


def compact_source(text):
    # A commented-out correct formula must not satisfy the source oracle.
    code = re.sub(r'/\*.*?\*/|//[^\n]*', '', text, flags=re.DOTALL)
    return re.sub(r'\s+', '', code)


def source_contract_violations(text):
    compact = compact_source(text)
    return [name for name, contract in SOURCE_CONTRACTS.items() if contract not in compact]


class ShaderNumeric(unittest.TestCase):
    def test_all_palette_endpoints_stop_order_continuity_and_channel_range(self):
        endpoints = {
            5:((.02,0,.25),(1,.95,.98)), 6:((0,0,.04),(1,1,.93)),
            7:((.01,.05,.18),(1,1,.87)), 8:((.03,.03,.03),(1,1,.98)),
            9:((.15,.01,0),(1,.98,.75)), 11:((.03,.03,.03),(1,.18,.04)),
            13:((.015,.04,.12),(.94,.99,1)), 14:((.05,.025,.01),(1,.89,.68)),
            15:((.005,.035,.005),(.67,1,.72))}
        self.assertEqual(tuple(ref.MODES), (3,4,5,6,7,8,9,11,13,14,15))
        for mode in ref.MODES:
            with self.subTest(mode=mode):
                if mode in endpoints:
                    self.assertEqual(ref.palette(0,mode), endpoints[mode][0])
                    for got,want in zip(ref.palette(1,mode),endpoints[mode][1]):
                        self.assertAlmostEqual(got,want,places=12)
                    stops=ref.PALETTES[mode]
                    self.assertEqual([p[0] for p in stops],sorted(p[0] for p in stops))
                    for p in stops:
                        at=ref.palette(p[0],mode)
                        for got,want in zip(at,p[1:]): self.assertAlmostEqual(got,want,places=12)
                        for t in (max(0,p[0]-1e-8),min(1,p[0]+1e-8)):
                            self.assertLess(max(abs(a-b) for a,b in zip(ref.palette(t,mode),at)),2e-6)
                for i in range(10001):
                    color=ref.palette(i/10000,mode)
                    self.assertTrue(all(math.isfinite(c) and -1e-14<=c<=1+1e-14 for c in color))

    def test_exact_temperature_tags_are_disjoint_and_other_stencils_are_not_targets(self):
        expected={241:.82,242:.56,243:.37,244:.24}
        for tag in range(256):
            self.assertEqual(ref.classify_stencil(tag),expected.get(tag))
        for tag,heat in expected.items():
            self.assertEqual(ref.classify_stencil(tag),heat)
            for edge in (tag-.25,tag+.25):
                self.assertIsNone(ref.classify_stencil(edge))
            for point in (tag-.2499,tag+.2499):
                self.assertEqual(ref.classify_stencil(point),heat)
        for invalid in (-1e30,1e30,float('nan'),float('inf'),-float('inf')):
            self.assertIsNone(ref.classify_stencil(invalid))

    def test_targets_do_not_depend_on_original_surface_color_or_blend_mode(self):
        # Masked surfaces keep their native materials. Only their original
        # visible depth and the owned tag determine this independent oracle.
        for tag,heat in {241:.82,242:.56,243:.37,244:.24}.items():
            for scene in ((0,0,0),(1,0,0),(0,0,1),(10,-3,.5)):
                rgb,branch=ref.composite(scene=scene,custom_stencil=tag,volume=0)
                self.assertEqual(branch,'target')
                self.assertAlmostEqual(rgb[0],heat,places=6)
            self.assertEqual(ref.composite(custom_stencil=tag,scene_depth=100,custom_depth=1000)[1],'world')

    def test_material_field_is_bounded_and_white_black_polarity_agree(self):
        rng=random.Random(20261020)
        for _ in range(2500):
            values=dict(base_color=tuple(rng.uniform(-2,3) for _ in range(3)),
                        roughness=rng.uniform(-2,3),metallic=rng.uniform(-2,3),ao=rng.uniform(-2,3),
                        normal=tuple(rng.uniform(-1,1) for _ in range(3)),view=(0,0,1),volume=rng.uniform(-1,1),
                        custom_stencil=rng.choice((241,242,243,244)),model=rng.choice((1,2,3,5,8)))
            white,branch=ref.composite(**values)
            black,_=ref.composite(mode=4,**values)
            self.assertEqual(branch,'target')
            self.assertTrue(.04<=white[0]<=.985)
            self.assertAlmostEqual(white[0]+black[0],1,places=12)

    def test_subsurface_models_do_not_turn_clothing_or_gear_into_skin(self):
        # SDK model2/5 occur on non-skin materials too: semantic class wins.
        for tag in (242,243,244):
            baseline=ref.composite(custom_stencil=tag,model=1)[0][0]
            for model in (2,3,5):
                self.assertAlmostEqual(ref.composite(custom_stencil=tag,model=model)[0][0],baseline,places=6)
        self.assertGreater(ref.composite(custom_stencil=241,model=5)[0][0],
                           ref.composite(custom_stencil=241,model=8)[0][0])

    def test_material_detail_remains_continuous_without_flat_skin_plateau(self):
        cloth=[ref.composite(custom_stencil=242,base_color=(i/100,)*3,volume=0)[0][0] for i in range(101)]
        self.assertGreater(cloth[-1]-cloth[0],.10)
        self.assertTrue(all(a<b for a,b in zip(cloth,cloth[1:])))
        skin=[ref.composite(custom_stencil=241,base_color=(v,)*3,volume=0)[0][0] for v in (0,1)]
        self.assertGreater(skin[-1]-skin[0],.05)
        self.assertLess(skin[-1]-skin[0],.07)
        self.assertGreater(skin[0],.70)
        self.assertLess(skin[-1],.90)
        self.assertLess(ref.composite(custom_stencil=242,ao=.2)[0][0],
                        ref.composite(custom_stencil=242,ao=1)[0][0])
        self.assertGreater(ref.composite(custom_stencil=241,metallic=1)[0][0],.70)

    def test_smooth_clothing_is_not_glass_and_eye_detail_survives(self):
        # Regression: glossy cloth/clear coat used to receive a large false
        # cooling term. Roughness alone must now have only a small response.
        for model in (1,4,5):
            values=[ref.composite(custom_stencil=242,model=model,roughness=r,volume=0)[0][0]
                    for r in (0,.12,.20,.38,1)]
            self.assertLess(max(values)-min(values),.04)
            self.assertGreater(min(values),.53)
        eye=[ref.composite(custom_stencil=241,model=9,base_color=(v,)*3)[0][0] for v in (0,.25,1)]
        self.assertTrue(all(a<b for a,b in zip(eye,eye[1:])))
        self.assertLess(max(eye),.44)

    def test_clothing_has_volume_without_clipped_white_or_black_plates(self):
        # Independent desired ranges with the ACTUAL runtime uniforms.
        for tag,low,high in ((241,.68,.96),(242,.31,.81),(243,.18,.56),(244,.11,.37)):
            values=[ref.composite(custom_stencil=tag,volume=.35,normal=n,view=(0,0,1),
                     base_color=(c,)*3,ao=ao)[0][0]
                    for n in ((0,0,1),(0,0,-1),(1,0,0)) for c in (0,.25,1) for ao in (0,1)]
            self.assertGreater(min(values),low);self.assertLess(max(values),high)
            self.assertGreater(max(values)-min(values),.10)

    def test_metallic_fabric_cannot_change_its_semantic_temperature_class(self):
        # Real regression: a BRDF flag used on cloth inserts/straps used to
        # override the complete living-body class with the cold metal level.
        for tag in (241,242,243):
            for color in (0,.25,1):
                for ao in (0,1):
                    for normal in ((0,0,1),(1,0,0),(0,0,-1)):
                        args=dict(custom_stencil=tag,base_color=(color,)*3,ao=ao,normal=normal,volume=.35)
                        plain=ref.composite(metallic=0,**args)[0][0]
                        coated=ref.composite(metallic=1,**args)[0][0]
                        self.assertLessEqual(abs(plain-coated),.01)
        warm=ref.composite(custom_stencil=242,metallic=1,volume=0)[0][0]
        metal=ref.composite(custom_stencil=244,metallic=1,volume=0)[0][0]
        self.assertGreater(warm,.54)
        self.assertLess(metal,.25)
        self.assertGreater(warm-metal,.29)

    def test_visible_radiance_lifts_highlights_but_preserves_cold_midtones(self):
        cold=ref.composite(scene=(.5,)*3,custom_stencil=0,world_floor=.08,world_ceiling=.5)[0][0]
        hot=ref.composite(scene=(1,)*3,custom_stencil=0,world_floor=.08,world_ceiling=.5)[0][0]
        self.assertLess(cold,.3);self.assertGreater(hot,.85)
        ramp=[ref.composite(scene=(v/100,)*3,custom_stencil=0)[0][0] for v in range(101)]
        self.assertTrue(all(a<b for a,b in zip(ramp,ramp[1:])))
        for v in (0,.5,.65,.8,1):
            wh=ref.composite(scene=(v,)*3,custom_stencil=0)[0][0]
            bh=ref.composite(scene=(v,)*3,custom_stencil=0,mode=4)[0][0]
            self.assertAlmostEqual(wh+bh,1)

    def test_bright_visible_world_radiance_uses_the_selected_color_palette(self):
        for mode in (5,6,7,8,11,13,14):
            with self.subTest(mode=mode):
                cold=ref.composite(mode=mode,scene=(.5,)*3,custom_stencil=0)[0]
                self.assertEqual(cold,(cold[0],)*3)
                hot=ref.composite(mode=mode,scene=(1,)*3,custom_stencil=0)[0]
                self.assertGreater(max(hot)-min(hot),.03)
        self.assertEqual(ref.composite(mode=9,scene=(1,.9,.8),custom_stencil=0)[0],
                         tuple(map(ref.f32,(1,.9,.8))))

    def test_selective_colour_palettes_tint_every_visible_temperature_tag(self):
        for mode in (8,11):
            for tag in (241,242,243,244):
                with self.subTest(mode=mode,tag=tag):
                    colour,branch=ref.composite(mode=mode,custom_stencil=tag,base_color=(0,0,0),ao=0)
                    self.assertEqual(branch,'target')
                    self.assertGreater(colour[0]-colour[2],.18)
            world,branch=ref.composite(mode=mode,custom_stencil=242,scene_depth=900)
            self.assertEqual(branch,'world')
            self.assertEqual(world,(world[0],)*3)

    def test_temporary_diagnostic_distinguishes_tag_depth_and_pass_categories(self):
        cases=[(dict(custom_stencil=0),(0,.65,.85)),
               (dict(scene_depth=0),(1,0,1)),
               (dict(custom_depth=float('nan')),(1,0,1)),
               (dict(custom_stencil=float('nan')),(1,0,1)),
               (dict(custom_depth=1001),(1,.8,0)),
               (dict(custom_depth=999),(.1,.2,1)),
               (dict(custom_depth=1000.2),(.1,.9,.15)),
               (dict(),(.1,.9,.15))]
        for args,wanted in cases:
            self.assertEqual(ref.composite(mode=15,**args)[0],wanted)
        # Diagnostic data must not bypass ordinary visibility admission.
        for mode in (3,4,5,6,7,8,9,11,13,14):
            self.assertEqual(ref.composite(mode=mode,custom_depth=1001)[1],'world')

    def test_bad_surface_inputs_use_finite_local_fallbacks(self):
        for value in (float('nan'),float('inf'),-float('inf')):
            for name in ('roughness','metallic','ao','model'):
                out,branch=ref.composite(**{name:value})
                self.assertEqual(branch,'target');self.assertTrue(all(math.isfinite(c) for c in out))
            self.assertEqual(ref.composite(base_color=(value,0,0)),ref.composite(base_color=(.25,)*3))

    def test_visible_geometry_volume_and_readable_world_defaults(self):
        front,_=ref.composite(normal=(0,0,1),view=(0,0,1))
        back,_=ref.composite(normal=(0,0,-1),view=(0,0,1))
        self.assertGreater(front[0]-back[0],.06)
        for normal in ((0,0,1),(0,0,-1),(1,0,0)):
            self.assertAlmostEqual(ref.composite(normal=normal,volume=0)[0][0],.82,places=6)
        for mode in ref.MODES:
            for value in (0,.01,.1,.5,1):
                color,branch=ref.composite(scene=(value,)*3,custom_stencil=0,mode=mode)
                self.assertEqual(branch,'world')
                if mode==9:self.assertEqual(color,(ref.f32(value),)*3)
                elif mode==15:self.assertEqual(color,(0,.65,.85))
                else:
                    if value<=.65 or mode in (3,4):
                        self.assertAlmostEqual(color[0],color[1]);self.assertAlmostEqual(color[1],color[2])
                    self.assertTrue(all(0<=c<=1 for c in color))
        self.assertAlmostEqual(ref.composite(scene=(0,)*3,custom_stencil=0)[0][0],.10,places=7)
        self.assertAlmostEqual(ref.composite(scene=(1,)*3,custom_stencil=0)[0][0],.868,places=7)

    def test_depth_boundary_against_independently_solved_occlusion_inequality(self):
        for depth in (1,100,1000,10000,100000,1000000):
            max_rear_gap=(.25+depth*.00001)/(1-.00001)
            self.assertTrue(ref.visible(depth,depth+max_rear_gap*.99))
            self.assertFalse(ref.visible(depth,depth+max_rear_gap*1.01))
            self.assertTrue(ref.visible(depth,depth))
            self.assertFalse(ref.visible(depth,depth+max(1,4*max_rear_gap)))
        self.assertTrue(ref.visible(10000,10000+.3)) # Explicit sub-tolerance residual, not absolute wall exclusion.
        self.assertFalse(ref.visible(10000,10000+1))
        for invalid in (0,-1,float('nan'),float('inf'),-float('inf')):
            self.assertFalse(ref.visible(invalid,1000));self.assertFalse(ref.visible(1000,invalid))

    def test_finite_world_level_and_volume_clamps_keep_the_documented_bounds(self):
        for floor in (-1e30,.02,.1,.25,1e30):
            for ceiling in (-1e30,.3,.46,.65,1e30):
                expected_floor=max(.02,min(.25,floor))
                expected_ceiling=max(.3,min(.65,ceiling))
                for mode in (3,4):
                    dark,_=ref.composite(scene=(0,)*3,custom_stencil=0,mode=mode,world_floor=floor,world_ceiling=ceiling)
                    light,_=ref.composite(scene=(1,)*3,custom_stencil=0,mode=mode,world_floor=floor,world_ceiling=ceiling)
                    self.assertAlmostEqual(dark[0],1-expected_floor if mode==4 else expected_floor,places=6)
                    highlight=expected_ceiling*.15+.94*.85
                    self.assertAlmostEqual(light[0],1-highlight if mode==4 else highlight,places=6)
                    self.assertTrue(all(math.isfinite(c) for c in dark+light))
        for mode in ref.MODES:
            for normal in ((0,0,-1),(1,0,0),(0,0,1)):
                self.assertEqual(ref.composite(volume=-1e30,mode=mode,normal=normal),ref.composite(volume=0,mode=mode,normal=normal))
                self.assertEqual(ref.composite(volume=1e30,mode=mode,normal=normal),ref.composite(volume=.25,mode=mode,normal=normal))

    def test_stencil_strict_boundaries_and_unsupported_modes_preserve_original_rgb(self):
        original=(2.25,-.25,.5)
        for mode in (-1e30,-1,0,1,2,2.49,10,12,15.5,16,1e30,float('nan'),float('inf')):
            self.assertEqual(ref.composite(scene=original,mode=mode),(original,'bypass'))
        for invalid in (-1e30,0,.49,255.5,256,1e30):
            self.assertEqual(ref.composite(stencil_id=invalid)[1],'world')
        for actual in (240,245,240.75,241.25):self.assertEqual(ref.composite(custom_stencil=actual)[1],'world')
        for actual in (240.7501,241,241.2499):self.assertEqual(ref.composite(custom_stencil=actual)[1],'target')
        self.assertEqual(ref.composite(scene=original,custom_stencil=0,mode=9),(original,'world'))

    def test_nonfinite_uniforms_bypass_and_bad_vectors_have_finite_fallback(self):
        original=(2.25,-.25,.5)
        for name in ('mode','stencil_id','volume','world_floor','world_ceiling'):
            for value in (float('nan'),float('inf'),-float('inf')):
                self.assertEqual(ref.composite(scene=original,**{name:value}),(original,'bypass'))
        for vector in ((0,0,0),(float('nan'),0,1),(float('inf'),0,1),(1e30,0,0)):
            self.assertEqual(ref.normal_shape(vector,(0,0,1)),.5)
            self.assertEqual(ref.normal_shape((0,0,1),vector),.5)
            for mode in ref.MODES:
                rgb,branch=ref.composite(mode=mode,normal=vector)
                self.assertEqual(branch,'target');self.assertTrue(all(math.isfinite(c) and 0<=c<=1 for c in rgb))

    def test_source_guards_precede_unsafe_operations(self):
        text=ref.SOURCE.read_text(encoding='utf-8')
        mode_cast=text.index('int mode = (int)floor')
        for uniform in ('ThermalMode','StencilID','VolumeStrength','WorldFloor','WorldCeiling'):
            self.assertIn(f'!isfinite({uniform})',text[:mode_cast])
        self.assertIn('ThermalMode < 2.5 || ThermalMode >= 15.5',text[:mode_cast])
        self.assertRegex(text,r'if \(StencilID >= \.5 && StencilID < 255\.5\) stencilID = \(int\)floor')
        normalize=text.index('n = normalize(n)')
        for length in ('normalLengthSquared','viewLengthSquared'):
            self.assertIn(f'isfinite({length})',text[:normalize])
        self.assertIn('clamp(VolumeStrength, 0.0, .25)',text)
        self.assertNotIn('EncodedBaseColor',text)
        self.assertIn('CustomStencil.r >= 240.5 && CustomStencil.r < 244.5',text[:text.index('tag = (int)floor')])
        # Establish that the CPU interval lookup is equivalent to the authored
        # HLSL branch selection, including its repeated final palette stops.
        ramp=text[text.index('float3 Ramp'):text.index('float3 Palette')]
        branches=re.findall(r'if \(t <= ([b-g])\.x\) return Segment\(t, ([a-f]), ([b-g])\);',ramp)
        self.assertEqual(branches,[(end,start,end) for start,end in zip('abcdef','bcdefg')])
        self.assertIn('return Segment(t, g, h);',ramp)

    def test_source_critical_mask_fusion_and_shape_contracts(self):
        # Bind the separate CPU reference to the authored formulas. This checks
        # source text only; it is explicitly not shader/GPU execution.
        text=ref.SOURCE.read_text(encoding='utf-8')
        self.assertEqual(source_contract_violations(text),[])
        for name,contract in SOURCE_CONTRACTS.items():
            with self.subTest(commented_out=name):
                commented=compact_source(text).replace(contract,'/*'+contract+'*/',1)
                self.assertIn(name,source_contract_violations(commented))

    def test_source_oracle_rejects_critical_boolean_depth_fusion_and_shape_mutations(self):
        text=compact_source(ref.SOURCE.read_text(encoding='utf-8'))
        self.assertEqual(source_contract_violations(text),[])
        for name,(contract_name,old,new) in SOURCE_CONTRACT_MUTATIONS.items():
            with self.subTest(mutation=name):
                original=SOURCE_CONTRACTS[contract_name]
                changed=original.replace(old,new,1)
                self.assertNotEqual(original,changed)
                self.assertEqual(text.count(original),1)
                mutated=text.replace(original,changed,1)
                self.assertIn(contract_name,source_contract_violations(mutated))


if __name__=='__main__':unittest.main()
