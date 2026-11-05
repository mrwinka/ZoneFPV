"""Actual X/409ad JSON schema with read-only injected negative fields."""
import copy
import importlib.util
from pathlib import Path
import unittest
from unittest.mock import patch

import derive_cook5_headless_package_v3 as derive

spec = importlib.util.spec_from_file_location('derive_v3_binding_builder', derive.BUILDER)
builder = importlib.util.module_from_spec(spec); spec.loader.exec_module(builder)

class AssetsOnlyBinding(unittest.TestCase):
    def setUp(self):
        self.runtime = derive.read(derive.CURRENT_RUNTIME_RECEIPT)
        self.owner = derive.read(derive.ASSET_OWNER_RECEIPT)
        self.original_read = derive.read

    def validate(self, runtime=None, owner=None):
        runtime = self.runtime if runtime is None else runtime
        owner = self.owner if owner is None else owner
        def read(path):
            if Path(path) == derive.CURRENT_RUNTIME_RECEIPT:
                return runtime
            if Path(path) == derive.ASSET_OWNER_RECEIPT:
                return owner
            return self.original_read(path)
        with patch.object(derive, 'read', side_effect=read):
            return derive.current_binding(builder)

    def test_actual_owner_has_no_mod_target_and_current_binding_closes(self):
        self.assertNotIn('target', self.owner)
        self.assertEqual(self.runtime['paks_root'], self.owner['paks_root'])
        self.assertEqual(self.validate()['current_runtime_receipt_sha256'], 'e7f1e2fe32ccd68cb2fc26f909e54d97b3e49d5ec26232e98a5614b0f1bc3210')

    def test_owner_paks_root_drift_rejected(self):
        owner = copy.deepcopy(self.owner); owner['paks_root'] = str(derive.HERE / 'foreign-paks')
        with self.assertRaises(AssertionError):
            self.validate(owner=owner)

    def test_correlated_paks_roots_must_still_match_actual_runtime_target_tree(self):
        runtime, owner = copy.deepcopy(self.runtime), copy.deepcopy(self.owner)
        runtime['paks_root'] = owner['paks_root'] = str(derive.HERE / 'foreign-paks')
        with self.assertRaises(AssertionError):
            self.validate(runtime, owner)

    def test_asset_hash_identity_mount_journals_remain_exact(self):
        for name in ('assets', 'asset_hashes', 'asset_identities', 'mount_binding'):
            with self.subTest(name=name):
                runtime = copy.deepcopy(self.runtime); runtime[name] = {}
                with self.assertRaises(AssertionError):
                    self.validate(runtime=runtime)

    def test_correlated_root_or_parent_receipt_drift_rejected(self):
        runtime, owner = copy.deepcopy(self.runtime), copy.deepcopy(self.owner)
        runtime['mount_binding']['root_mount_receipt_sha256'] = owner['mount_binding']['root_mount_receipt_sha256'] = '0' * 64
        with self.assertRaises(AssertionError):
            self.validate(runtime, owner)
        owner = copy.deepcopy(self.owner); owner['parent_asset_owner_receipt_sha256'] = '0' * 64
        with self.assertRaises(AssertionError):
            self.validate(owner=owner)

    def test_asset_transaction_drift_rejected(self):
        owner = copy.deepcopy(self.owner); owner['transaction'] = 'foreign'
        with self.assertRaises(AssertionError):
            self.validate(owner=owner)

if __name__ == '__main__':
    unittest.main(verbosity=2)
