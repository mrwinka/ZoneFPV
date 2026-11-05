"""Commandlet-free UE 5.5 API contract fixture; this is not an engine compiler."""
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

SOURCE = Path(__file__).resolve().parents[1] / 'author_material.py'
INPUTS = ['SceneColor', 'WorldNormal', 'SceneDepth',
          'CustomDepth', 'CustomStencil', 'SurfaceBaseColor', 'SurfaceRoughness',
          'SurfaceMetallic', 'SurfaceAO', 'SurfaceModel', 'CameraVector', 'ThermalMode',
          'StencilID', 'VolumeStrength', 'WorldFloor', 'WorldCeiling']
SCENE_BUFFER_INPUTS = ['WorldNormal', 'SceneDepth', 'CustomDepth', 'CustomStencil',
                       'SurfaceBaseColor', 'SurfaceRoughness', 'SurfaceMetallic', 'SurfaceAO', 'SurfaceModel']
SDK_BUFFER_UV_CODE = 'return ViewportUVToSceneTextureUV(GetViewportUV(Parameters), 26);'


class EditorObject:
    def __init__(self):
        self.properties = {}

    def set_editor_property(self, name, value):
        self.properties[name] = value

    def get_editor_property(self, name):
        return self.properties[name]


class Material(EditorObject):
    pass


class CustomInput(EditorObject):
    def set_editor_property(self, name, value):
        # UE 5.5 CustomInput exposes input_name, not the native FExpressionInput.
        if name != 'input_name':
            raise AssertionError('CustomInput has no writable input connection')
        super().set_editor_property(name, value)


class SceneTexture(EditorObject):
    pass


class Scalar(EditorObject):
    pass


class CameraVector(EditorObject):
    pass


class Custom(EditorObject):
    def __init__(self):
        super().__init__()
        empty = CustomInput()
        empty.set_editor_property('input_name', '')
        self.properties['inputs'] = [empty]


class Graph(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.directory = Path(self.temp.name)
        self.project = self.directory / 'Stalker2.uproject'
        self.project.write_text('{"FileVersion":3}')
        self.asset_file = self.directory / 'Content/ZoneFPV/Thermal/M_PP_ThermalStencilComposite.uasset'
        self.material = Material()
        self.nodes = []
        self.connections = []
        self.property_connections = []
        self.saves = 0
        self.compiles = 0
        self.creates = 0
        self.deletes = 0
        self.existing = False
        self.loaded = self.material
        self.save_ok = True
        self.fail_pin = None
        self.fail_uv_target = None
        self.scene_uv_inputs = {}
        self.fail_output = False
        self.bad_input_names = False
        self.bad_scalar = None
        self.bad_property = None

        def create_asset(*args):
            self.creates += 1
            return self.material

        def delete_expressions(material):
            self.assertIs(material, self.material)
            self.deletes += 1
            self.nodes.clear()

        def expression(material, cls, x, y):
            self.assertIs(material, self.material)
            node = cls()
            self.nodes.append(node)
            return node

        def input_names(node):
            if isinstance(node, SceneTexture):
                return self.scene_uv_inputs.get(node.get_editor_property('desc'), ['UVs'])
            names = [str(item.get_editor_property('input_name')) for item in node.get_editor_property('inputs')]
            return [''] + names if self.bad_input_names else names

        def connect(source, output, target, name):
            self.assertEqual(output, '')  # Documented first-output selector.
            self.assertIn(name, input_names(target))
            self.connections.append((source, output, target, name))
            return name != self.fail_pin and not (isinstance(target, SceneTexture)
                and target.get_editor_property('desc') == self.fail_uv_target)

        def connect_property(node, output, prop):
            self.property_connections.append((node, output, prop))
            return not self.fail_output

        def recompile(material):
            self.compiles += 1
            if self.bad_property:
                material.properties[self.bad_property] = 'unexpected'

        def scalar_default(material, name):
            if self.bad_scalar == name:
                return float('nan')
            return next(node.get_editor_property('default_value') for node in self.nodes
                        if isinstance(node, Scalar) and node.get_editor_property('parameter_name') == name)

        def save(material, only_if_is_dirty):
            self.assertFalse(only_if_is_dirty)
            self.saves += 1
            if self.save_ok:
                self.asset_file.parent.mkdir(parents=True, exist_ok=True)
                self.asset_file.write_bytes(b'fixture editor package, not a real uasset')
            return self.save_ok

        fake = SimpleNamespace(
            Paths=SimpleNamespace(project_dir=lambda: str(self.directory), get_project_file_path=lambda: str(self.project)),
            SystemLibrary=SimpleNamespace(get_engine_version=lambda: '5.5.4-fixture'),
            Name=str, Material=Material, CustomInput=CustomInput, MaterialFactoryNew=lambda: object(),
            MaterialExpressionSceneTexture=SceneTexture, MaterialExpressionScalarParameter=Scalar,
            MaterialExpressionCameraVectorWS=CameraVector, MaterialExpressionCustom=Custom,
            MaterialDomain=SimpleNamespace(MD_POST_PROCESS=4),
            MaterialShadingModel=SimpleNamespace(MSM_UNLIT=0),
            BlendableLocation=SimpleNamespace(BL_SCENE_COLOR_AFTER_TONEMAPPING=0),
            CustomMaterialOutputType=SimpleNamespace(CMOT_FLOAT2=1, CMOT_FLOAT3=2),
            MaterialProperty=SimpleNamespace(MP_EMISSIVE_COLOR=0),
            SceneTextureId=SimpleNamespace(PPI_POST_PROCESS_INPUT0=14, PPI_STORED_BASE_COLOR=26,
                                           PPI_WORLD_NORMAL=8, PPI_SCENE_DEPTH=1,
                                           PPI_CUSTOM_DEPTH=13, PPI_CUSTOM_STENCIL=25,
                                           PPI_BASE_COLOR=5,PPI_ROUGHNESS=11,PPI_METALLIC=7,
                                           PPI_MATERIAL_AO=12,PPI_SHADING_MODEL_ID=23),
            AssetToolsHelpers=SimpleNamespace(get_asset_tools=lambda: SimpleNamespace(create_asset=create_asset)),
            EditorAssetLibrary=SimpleNamespace(does_asset_exist=lambda path: path == '/Engine/Maps/Entry' or self.existing,
                does_directory_exist=lambda _: True, load_asset=lambda _: self.loaded, save_loaded_asset=save),
            MaterialEditingLibrary=SimpleNamespace(delete_all_material_expressions=delete_expressions,
                create_material_expression=expression, get_material_expression_input_names=input_names,
                connect_material_expressions=connect, connect_material_property=connect_property,
                recompile_material=recompile, get_material_default_scalar_parameter_value=scalar_default))
        self.environment = patch.dict(os.environ, {'ZONEFPV_THERMAL_PROJECT_PATH': str(self.project),
            'ZONEFPV_THERMAL_PACKAGE_ROOT': '/Game/ZoneFPV/Thermal', 'ZONEFPV_THERMAL_BUILD_TOKEN': 'fixture'})
        self.environment.start()
        self.unreal_module = patch.dict(sys.modules, {'unreal': fake})
        self.unreal_module.start()
        spec = importlib.util.spec_from_file_location('thermal_graph_fixture', SOURCE)
        self.module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.module)

    def tearDown(self):
        self.unreal_module.stop()
        self.environment.stop()
        self.temp.cleanup()

    def test_real_node_contract_replaces_default_pin_and_connects_all_inputs(self):
        result = self.module.author()
        self.assertEqual(result['state'], 'editor_asset_authored')
        self.assertEqual(result['custom_input_names'], INPUTS)
        self.assertEqual([c[3] for c in self.connections if isinstance(c[2], Custom)], INPUTS)
        self.assertEqual(len(self.nodes), 18)
        textures = [n for n in self.nodes if isinstance(n, SceneTexture)]
        self.assertEqual([n.get_editor_property('scene_texture_id') for n in textures], [14,8,1,13,25,26,11,7,12,23])
        self.assertTrue(all(n.get_editor_property('filtered') is False for n in textures))
        self.assertEqual(len(self.property_connections), 1)
        self.assertTrue(self.material.get_editor_property('disable_pre_exposure_scale'))
        self.assertEqual(self.material.get_editor_property('blendable_location'), 0)
        self.assertFalse(self.material.get_editor_property('enable_stencil_test'))
        self.assertEqual(self.saves, 1)
        self.assertEqual(result['source_material_sha256'], hashlib.sha256(self.asset_file.read_bytes()).hexdigest())
        self.assertTrue(result['cook_map_available'])
        self.assertFalse(result['ue_material_compile_verified'])
        self.assertFalse(result['ue_cook_succeeded'])

    def test_each_required_connection_failure_prevents_save(self):
        for name in INPUTS:
            with self.subTest(pin=name):
                self.fail_pin = name
                with self.assertRaisesRegex(RuntimeError, 'Could not connect custom'):
                    self.module.author()
                self.assertEqual(self.saves, 0)

    def test_output_connection_failure_prevents_save(self):
        self.fail_output = True
        with self.assertRaisesRegex(RuntimeError, 'compositor output'):
            self.module.author()
        self.assertEqual(self.saves, 0)

    def test_unexpected_default_pin_prevents_all_connections_and_save(self):
        self.bad_input_names = True
        with self.assertRaisesRegex(RuntimeError, 'input pins failed readback'):
            self.module.author()
        self.assertFalse(any(isinstance(connection[2], Custom) for connection in self.connections))
        self.assertEqual(self.compiles, 0)
        self.assertEqual(self.saves, 0)

    def test_nine_scene_buffer_inputs_share_private_float2_mapping_and_scene_color_keeps_default(self):
        self.module.author()
        uv_connections = [connection for connection in self.connections if isinstance(connection[2], SceneTexture)]
        self.assertEqual(len(uv_connections), 9)
        self.assertEqual([connection[2].get_editor_property('desc') for connection in uv_connections], SCENE_BUFFER_INPUTS)
        self.assertEqual([connection[2].get_editor_property('scene_texture_id') for connection in uv_connections], [8,1,13,25,26,11,7,12,23])
        uv = uv_connections[0][0]
        self.assertIsInstance(uv, Custom)
        self.assertTrue(all(connection[0] is uv for connection in uv_connections))
        self.assertTrue(all(connection[1] == '' and connection[3] == 'UVs' for connection in uv_connections))
        self.assertEqual(uv.get_editor_property('output_type'), 1)
        self.assertEqual(uv.get_editor_property('inputs'), [])
        self.assertTrue(uv.get_editor_property('description'))
        self.assertEqual(self.module.SCENE_BUFFER_UV_CODE, SDK_BUFFER_UV_CODE)
        self.assertEqual(uv.get_editor_property('code'), SDK_BUFFER_UV_CODE)
        scene_color = next(node for node in self.nodes if isinstance(node, SceneTexture)
                           and node.get_editor_property('scene_texture_id') == 14)
        self.assertFalse(any(connection[2] is scene_color for connection in self.connections))
        self.assertEqual(self.compiles, 1)
        self.assertEqual(self.saves, 1)

    def test_missing_unexpected_or_multiple_scene_uv_pins_fail_before_compile(self):
        for name in SCENE_BUFFER_INPUTS:
            for pins in ([], ['Coordinates'], ['UVs', 'Other'], ['UVs', 'UVs']):
                with self.subTest(texture=name, pins=pins):
                    self.scene_uv_inputs = {name: pins}
                    self.connections.clear()
                    with self.assertRaises(RuntimeError):
                        self.module.author()
                    self.assertEqual(self.compiles, 0)
                    self.assertEqual(self.saves, 0)
                    self.assertFalse(any(isinstance(connection[2], SceneTexture)
                        and connection[2].get_editor_property('desc') == name for connection in self.connections))

    def test_each_scene_uv_connection_failure_stops_before_compile(self):
        for name in SCENE_BUFFER_INPUTS:
            with self.subTest(texture=name):
                self.fail_uv_target = name
                with self.assertRaises(RuntimeError):
                    self.module.author()
                self.assertEqual(self.compiles, 0)
                self.assertEqual(self.saves, 0)

    def test_nonfinite_scalar_and_flag_mutation_prevent_save(self):
        self.bad_scalar = 'ThermalMode'
        with self.assertRaisesRegex(RuntimeError, 'scalar parameter failed readback'):
            self.module.author()
        self.bad_scalar = None
        self.bad_property = 'disable_pre_exposure_scale'
        with self.assertRaisesRegex(RuntimeError, 'material property failed readback'):
            self.module.author()
        self.assertEqual(self.saves, 0)

    def test_failed_save_is_not_reported_as_authored(self):
        self.save_ok = False
        with self.assertRaisesRegex(RuntimeError, 'Could not save'):
            self.module.author()

    def test_unreadable_owned_existing_package_is_not_recreated(self):
        self.existing = True
        self.loaded = None
        marker = self.directory / 'Saved/ZoneFPVThermal/asset-ownership.json'
        marker.parent.mkdir(parents=True)
        marker.write_text(json.dumps({'schema':1, 'created_by':'ZoneFPV thermal material authoring',
            'project':str(self.project.resolve()), 'assets':[self.module.ASSET_PATH]}))
        self.asset_file.parent.mkdir(parents=True, exist_ok=True)
        self.asset_file.write_bytes(b'owned unreadable fixture')
        row = SimpleNamespace(is_valid=lambda: True, package_name=self.module.ASSET_PATH,
            asset_name=self.module.ASSET_NAME, asset_class_path=SimpleNamespace(package_name='/Script/Engine', asset_name='Material'))
        self.module.unreal.AssetRegistryHelpers = SimpleNamespace(get_asset_registry=lambda:
            SimpleNamespace(scan_paths_synchronous=lambda *a, **kw: None,
                get_assets_by_package_name=lambda *a, **kw: [row]))
        with self.assertRaisesRegex(RuntimeError, 'Could not load the existing owned'):
            self.module.author()
        self.assertEqual(self.creates, 0)
        self.assertEqual(self.deletes, 0)


class CoordinateMapping(unittest.TestCase):
    @staticmethod
    def sdk_reference_mapping(pixel, output_min, output_size, render_min, render_size, buffer_size):
        # Independent scalar model of SDK GetViewportUV followed by
        # ViewportUVToSceneTextureUV; no production helper is called here.
        viewport = tuple((pixel[axis] - output_min[axis]) / output_size[axis] for axis in (0, 1))
        return tuple((render_min[axis] + viewport[axis] * render_size[axis]) / buffer_size[axis] for axis in (0, 1))

    def test_lower_resolution_and_offset_view_rect_map_output_center_to_render_center(self):
        pixel = (992.0, 558.0)
        buffer_size = (1280.0, 720.0)
        mapped = self.sdk_reference_mapping(pixel, (32.0, 18.0), (1920.0, 1080.0),
            (128.0, 72.0), (960.0, 540.0), buffer_size)
        expected_render_center = (608.0 / 1280.0, 342.0 / 720.0)
        old_default = tuple(pixel[axis] / buffer_size[axis] for axis in (0, 1))
        for axis in (0, 1):
            self.assertAlmostEqual(mapped[axis], expected_render_center[axis])
            self.assertAlmostEqual(mapped[axis], .475)
            self.assertAlmostEqual(old_default[axis], .775)
            self.assertGreater(abs(old_default[axis] - mapped[axis]), .29)

    def test_matching_output_and_render_rect_is_identity_at_100_percent(self):
        for pixel in ((32.5, 18.5), (512.0, 288.0), (991.5, 557.5)):
            with self.subTest(pixel=pixel):
                mapped = self.sdk_reference_mapping(pixel, (32.0, 18.0), (960.0, 540.0),
                    (32.0, 18.0), (960.0, 540.0), (1024.0, 576.0))
                for axis, extent in enumerate((1024.0, 576.0)):
                    self.assertAlmostEqual(mapped[axis], pixel[axis] / extent)


if __name__ == '__main__':
    unittest.main()
