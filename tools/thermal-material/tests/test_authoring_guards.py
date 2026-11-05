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

class Guards(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.directory = Path(self.temp.name)
        self.project = self.directory / 'Stalker2.uproject'
        self.project.write_text('{"FileVersion":3}')
        self.mutations = []
        self.existing = True
        self.environment = patch.dict(os.environ, {'ZONEFPV_THERMAL_PROJECT_PATH': str(self.project),
                                                   'ZONEFPV_THERMAL_PACKAGE_ROOT': '/Game/ZoneFPV/Thermal'})
        self.environment.start()
        def make_directory(_):
            self.mutations.append('make_directory')
            raise RuntimeError('entered_owned_namespace')
        fake = SimpleNamespace(
            Name=str,
            Paths=SimpleNamespace(project_dir=lambda: str(self.directory), get_project_file_path=lambda: str(self.project)),
            SystemLibrary=SimpleNamespace(get_engine_version=lambda: '5.5.4-fixture'),
            MaterialEditingLibrary=SimpleNamespace(),
            EditorAssetLibrary=SimpleNamespace(does_asset_exist=lambda _: self.existing,
                                               does_directory_exist=lambda _: False,
                                               make_directory=make_directory))
        self.unreal_module = patch.dict(sys.modules, {'unreal': fake})
        self.unreal_module.start()
        spec = importlib.util.spec_from_file_location('thermal_fixture', SOURCE)
        self.module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.module)

    def tearDown(self):
        self.environment.stop()
        self.unreal_module.stop()
        self.temp.cleanup()

    def test_existing_unmanaged_private_asset_cannot_be_overwritten(self):
        with self.assertRaisesRegex(RuntimeError, 'existing unmanaged asset'):
            self.module.author()
        self.assertEqual(self.mutations, [])
        self.assertFalse((self.directory / 'Saved').exists())

    def test_new_private_game_namespace_passes_without_plugin_mount(self):
        self.existing = False
        with self.assertRaisesRegex(RuntimeError, 'entered_owned_namespace'):
            self.module.author()
        self.assertEqual(self.mutations, ['make_directory'])

    def test_foreign_namespace_is_rejected_before_asset_api(self):
        self.module.PACKAGE = '/Game/Vanilla'
        with self.assertRaisesRegex(RuntimeError, 'namespace is writable'):
            self.module.author()
        self.assertEqual(self.mutations, [])

    def test_ownership_ledger_cannot_cross_projects(self):
        marker = self.directory / 'Saved/ZoneFPVThermal/asset-ownership.json'
        marker.parent.mkdir(parents=True)
        marker.write_text(json.dumps({'schema': 1, 'created_by': 'ZoneFPV thermal material authoring',
                                      'project': str(self.directory / 'Other.uproject'), 'assets': []}))
        with self.assertRaisesRegex(RuntimeError, 'ownership ledger'):
            self.module.author()
        self.assertEqual(self.mutations, [])

    def test_existing_owned_disk_package_must_be_discovered_before_use(self):
        source = self.directory / 'M.uasset'
        source.write_bytes(b'existing owned source')
        calls = []
        registered = False
        def scan(paths, force_rescan):
            nonlocal registered
            calls.append((paths, force_rescan))
            registered = True
        row = SimpleNamespace(is_valid=lambda: True, package_name='/ZoneFPVThermal/Thermal/M',
            asset_name='M', asset_class_path=SimpleNamespace(package_name='/Script/Engine', asset_name='Material'))
        self.module.unreal.AssetRegistryHelpers = SimpleNamespace(get_asset_registry=lambda:
            SimpleNamespace(scan_paths_synchronous=scan, get_assets_by_package_name=lambda *a, **kw: [row]))
        assets = SimpleNamespace(does_asset_exist=lambda _: registered)
        self.assertTrue(self.module.discover_owned_asset(assets, '/ZoneFPVThermal/Thermal/M',
            '/ZoneFPVThermal/Thermal', source, True))
        self.assertEqual(calls, [(['/ZoneFPVThermal/Thermal'], True)])

    def test_existing_disk_package_missing_from_registry_never_authorizes_creation(self):
        source = self.directory / 'M.uasset'
        source.write_bytes(b'present but not registered')
        self.module.unreal.AssetRegistryHelpers = SimpleNamespace(get_asset_registry=lambda:
            SimpleNamespace(scan_paths_synchronous=lambda *a, **kw: None))
        with self.assertRaisesRegex(RuntimeError, 'refusing duplicate creation'):
            self.module.discover_owned_asset(SimpleNamespace(does_asset_exist=lambda _: False),
                '/ZoneFPVThermal/Thermal/M', '/ZoneFPVThermal/Thermal', source, True)

    def test_unowned_disk_package_refused_before_registry_scan(self):
        source = self.directory / 'M.uasset'
        source.write_bytes(b'unrelated source')
        with self.assertRaisesRegex(RuntimeError, 'existing unmanaged asset'):
            self.module.discover_owned_asset(None, '/ZoneFPVThermal/Thermal/M',
                '/ZoneFPVThermal/Thermal', source, False)

    def test_owned_disk_package_requires_discovery_api(self):
        source = self.directory / 'M.uasset'
        source.write_bytes(b'owned source')
        with self.assertRaisesRegex(RuntimeError, 'discovery is unavailable'):
            self.module.discover_owned_asset(None, '/ZoneFPVThermal/Thermal/M',
                '/ZoneFPVThermal/Thermal', source, True)

if __name__ == '__main__':
    unittest.main()
