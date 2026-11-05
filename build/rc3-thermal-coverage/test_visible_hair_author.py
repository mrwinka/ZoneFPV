"""Mocked author derivative regression; no SDK/material compiler execution."""
import hashlib
import importlib.util
from pathlib import Path
import sys
import unittest

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
spec = importlib.util.spec_from_file_location('visible_hair_base_graph_fixture', ROOT / 'tools/thermal-material/tests/test_authoring_graph.py')
base = importlib.util.module_from_spec(spec); spec.loader.exec_module(base)
base.SOURCE = HERE / 'author_material_visible_hair.py'

class VisibleHairAuthor(base.Graph):
    def corrupt_recompile(self, change):
        library = sys.modules['unreal'].MaterialEditingLibrary
        original = library.recompile_material
        def corrupt(material):
            original(material); change()
        library.recompile_material = corrupt

    def test_fresh_actual_expression_receipt(self):
        result = self.module.author()
        actual = result['visible_hair_graph_readback']
        self.assertEqual(actual['code_normalized_utf8_sha256'], hashlib.sha256((ROOT / 'tools/thermal-material/thermal_composite.hlsl').read_text().encode()).hexdigest())
        self.assertEqual(actual['scene_textures_actual']['SurfaceModel'], '23')
        self.assertTrue(actual['all_scene_textures_unfiltered'])
        self.assertEqual(actual['uv_code_actual'], base.SDK_BUFFER_UV_CODE)
        self.assertFalse(actual['independent_deserialize_verified'])

    def test_native_code_change_rejects_before_save(self):
        def change():
            node = next(n for n in self.nodes if isinstance(n, base.Custom) and n.get_editor_property('output_type') == 2)
            node.properties['code'] = 'return 0;'
        self.corrupt_recompile(change)
        with self.assertRaisesRegex(RuntimeError, 'custom code/output readback'):
            self.module.author()
        self.assertEqual(self.saves, 0)

    def test_wrong_surface_model_binding_rejects_before_save(self):
        def change():
            node = next(n for n in self.nodes if isinstance(n, base.SceneTexture) and n.get_editor_property('desc') == 'SurfaceModel')
            node.properties['scene_texture_id'] = 8
        self.corrupt_recompile(change)
        with self.assertRaisesRegex(RuntimeError, 'binding/filter readback mismatch: SurfaceModel'):
            self.module.author()
        self.assertEqual(self.saves, 0)

    def test_filtered_depth_rejects_before_save(self):
        def change():
            node = next(n for n in self.nodes if isinstance(n, base.SceneTexture) and n.get_editor_property('desc') == 'CustomDepth')
            node.properties['filtered'] = True
        self.corrupt_recompile(change)
        with self.assertRaisesRegex(RuntimeError, 'binding/filter readback mismatch: CustomDepth'):
            self.module.author()
        self.assertEqual(self.saves, 0)

    def test_wrong_UV_code_rejects_before_save(self):
        def change():
            node = next(n for n in self.nodes if isinstance(n, base.Custom) and n.get_editor_property('output_type') == 1)
            node.properties['code'] = 'return 0;'
        self.corrupt_recompile(change)
        with self.assertRaisesRegex(RuntimeError, 'shared UV readback mismatch'):
            self.module.author()
        self.assertEqual(self.saves, 0)

    def test_native_code_change_during_save_never_publishes_success(self):
        assets = sys.modules['unreal'].EditorAssetLibrary
        original = assets.save_loaded_asset
        def save(material, only_if_is_dirty):
            result = original(material, only_if_is_dirty)
            node = next(n for n in self.nodes if isinstance(n, base.Custom) and n.get_editor_property('output_type') == 2)
            node.properties['code'] = 'return 0;'
            return result
        assets.save_loaded_asset = save
        with self.assertRaisesRegex(RuntimeError, 'custom code/output readback'):
            self.module.author()
        self.assertEqual(self.saves, 1)

if __name__ == '__main__':
    unittest.main(verbosity=2)
