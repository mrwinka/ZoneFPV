import importlib.util
from pathlib import Path
from types import SimpleNamespace
import tempfile
import unittest

spec = importlib.util.spec_from_file_location('discovery_fixture', Path(__file__).resolve().parents[1] / 'asset_discovery.py')
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class Discovery(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.source = Path(self.temp.name).resolve() / 'M.uasset'
        self.source.write_bytes(b'owned editor source')
        self.package = '/ZoneFPVThermal/Thermal'
        self.asset = self.package + '/M'
        self.exists = False
        self.scans = []
        self.queries = []
        self.row = SimpleNamespace(is_valid=lambda: True, package_name=self.asset,
            asset_name='M', asset_class_path=SimpleNamespace(package_name='/Script/Engine', asset_name='Material'))
        self.rows = [self.row]
        def scan(paths, force_rescan):
            self.scans.append((paths, force_rescan))
            self.exists = True
        def query(name, include_only_on_disk_assets):
            self.queries.append((name, include_only_on_disk_assets))
            return self.rows
        self.registry = SimpleNamespace(scan_paths_synchronous=scan, get_assets_by_package_name=query)
        self.unreal = SimpleNamespace(Name=str, AssetRegistryHelpers=SimpleNamespace(get_asset_registry=lambda: self.registry))
        self.assets = SimpleNamespace(does_asset_exist=lambda _: self.exists)

    def tearDown(self):
        self.temp.cleanup()

    def discover(self, owned=True):
        return module.discover_owned_asset(self.unreal, self.assets, self.asset, self.package, self.source, owned)

    def test_private_scan_then_exact_on_disk_metadata(self):
        self.assertTrue(self.discover())
        self.assertEqual(self.scans, [([self.package], True)])
        self.assertEqual(self.queries, [(self.asset, True)])

    def test_registry_miss_never_becomes_creation_permission(self):
        self.registry.scan_paths_synchronous=lambda *a, **kw: None
        with self.assertRaisesRegex(RuntimeError, 'refusing duplicate creation'): self.discover()
        self.assertEqual(self.queries, [])

    def test_missing_file_and_registry_entry_is_only_create_case(self):
        self.source.unlink()
        self.assertFalse(self.discover(owned=False))
        self.assertEqual(self.scans, [])

    def test_stale_registry_entry_without_source_is_rejected(self):
        self.source.unlink(); self.exists=True
        with self.assertRaisesRegex(RuntimeError, 'stale package load'): self.discover()

    def test_unowned_file_rejected_before_any_registry_call(self):
        with self.assertRaisesRegex(RuntimeError, 'existing unmanaged'): self.discover(False)
        self.assertEqual(self.scans, [])

    def test_wrong_validity_package_name_or_class_is_rejected(self):
        changes = [lambda: setattr(self.row, 'is_valid', lambda: False),
            lambda: setattr(self.row, 'package_name', '/Other/M'),
            lambda: setattr(self.row, 'asset_name', 'Other'),
            lambda: setattr(self.row.asset_class_path, 'package_name', '/Script/Other'),
            lambda: setattr(self.row.asset_class_path, 'asset_name', 'MaterialInstanceConstant')]
        for change in changes:
            with self.subTest(change=change):
                self.row.is_valid=lambda: True; self.row.package_name=self.asset; self.row.asset_name='M'
                self.row.asset_class_path=SimpleNamespace(package_name='/Script/Engine', asset_name='Material')
                change()
                with self.assertRaisesRegex(RuntimeError, 'metadata does not match'): self.discover()

    def test_zero_or_ambiguous_metadata_is_rejected(self):
        for rows in ([], [self.row, self.row]):
            self.rows=rows
            with self.assertRaisesRegex(RuntimeError, 'exactly one'): self.discover()

    def test_nonboolean_registry_result_is_rejected(self):
        self.assets.does_asset_exist=lambda _: 'yes'
        with self.assertRaisesRegex(RuntimeError, 'existence result'): self.discover()

    def test_filename_and_virtual_path_must_agree(self):
        self.asset=self.package+'/Other'
        with self.assertRaisesRegex(RuntimeError, 'do not match'): self.discover()
        self.assertEqual(self.scans, [])

    def test_file_disappearing_during_metadata_query_is_rejected(self):
        def query(*a, **kw):
            self.source.unlink()
            return self.rows
        self.registry.get_assets_by_package_name=query
        with self.assertRaisesRegex(RuntimeError, 'changed during discovery'): self.discover()


if __name__ == '__main__': unittest.main()
