"""Isolated writer/ownership faults; no Unreal process, cook or game proof."""
import hashlib
import importlib.util
import json
from pathlib import Path
from types import SimpleNamespace
import unittest
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
SPEC = importlib.util.spec_from_file_location("gfd_namespace_fixture", HERE / "test_mod_namespace.py")
NS = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(NS)
AUTHOR = HERE.parent / "author_gfd.py"
SPEC = importlib.util.spec_from_file_location("gfd_writer_fixture", AUTHOR)
GFD = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(GFD)


class GFDTests(unittest.TestCase):
    digest = staticmethod(NS.NamespaceTests.digest)
    write_receipt = NS.NamespaceTests.write_receipt
    convert = NS.NamespaceTests.convert

    def setUp(self):
        NS.NamespaceTests.setUp(self)
        self.source = self.content / "ZoneFPVThermal.uasset"
        self.build = self.directory / "build"
        self.build.mkdir()
        self.cook = self.directory / "cook3.json"
        self.cooked_artifact = self.directory / "Staged/cook3-preserved.pak"
        self.cooked_artifact.parent.mkdir()
        self.cooked_artifact.write_bytes(b"unchanged staged cook3 fixture")
        self.cook.write_text(json.dumps({"state": "fixture_cook", "files": [
            {"relative_path": "Staged/cook3-preserved.pak", "source": str(self.cooked_artifact),
             "sha256": self.digest(self.cooked_artifact)}]}))
        self.originals = {}
        for name in GFD.ORIGINALS:
            path = self.content / "Thermal" / name
            path.parent.mkdir(exist_ok=True)
            path.write_bytes(("unchanged original " + name).encode())
            self.originals[name] = self.digest(path)
        self.mode = "AuthorOnly"
        self.token = "e" * 32
        self.attempt = self.build / ("attempt-" + self.token)
        self.attempt.mkdir()
        self.request = self.attempt / "request.json"
        self.created = self.saved = self.loads = self.sets = 0
        self.registered = False
        self.save_ok = self.write_file = True
        self.create_hook = self.save_hook = None
        self.bad_class = self.bad_path = self.bad_plugin = self.bad_arrays = False
        self.klass = SimpleNamespace(get_path_name=lambda: GFD.CLASS)
        self.asset = SimpleNamespace(
            get_path_name=lambda: "/Wrong.Asset" if self.bad_path else GFD.OBJECT,
            get_class=lambda: SimpleNamespace(get_path_name=lambda: "/Script/Engine.DataAsset") if self.bad_class else self.klass,
            get_editor_property=lambda name: [None] if self.bad_arrays else [],
            set_editor_property=self.set_array)
        fixture = self
        class Factory:
            def set_editor_property(self, name, value): self.value = value
            def get_editor_property(self, name): return self.value
        class GameFeatureData:
            @classmethod
            def get_plugin_name(cls, gfd):
                fixture.assertIs(gfd, fixture.asset)
                return "Other" if fixture.bad_plugin else GFD.MOD
        self.api.SystemLibrary = SimpleNamespace(get_engine_version=lambda: "5.5.4 fixture")
        self.api.load_class = lambda outer, name: self.klass
        self.api.DataAssetFactory = Factory
        self.api.GameFeatureData = GameFeatureData
        self.api.AssetToolsHelpers = SimpleNamespace(get_asset_tools=lambda: SimpleNamespace(create_asset=self.create))
        self.api.EditorAssetLibrary = SimpleNamespace(does_asset_exist=lambda path: fixture.registered,
                                                     save_loaded_asset=self.save, load_asset=self.load)
        self.patches = []
        changes = {"PROJECT": self.project, "BUILD": self.build, "CREATION": self.receipt_path,
                   "COOK3": self.cook, "HELPER": HERE.parent / "mod_namespace.py",
                   "DESCRIPTOR_HASH": self.digest(self.descriptor), "ORIGINALS": self.originals,
                   "EVIDENCE_HASHES": {"creation": self.digest(self.receipt_path), "cook3": self.digest(self.cook),
                                       "namespace_helper": self.digest(HERE.parent / "mod_namespace.py")}}
        for name, value in changes.items():
            item = patch.object(GFD, name, value)
            item.start()
            self.patches.append(item)
        self.make_request()

    def tearDown(self):
        for item in reversed(self.patches): item.stop()
        self.temp.cleanup()

    def make_request(self, mode=None):
        self.data = GFD.build_request(self.token, mode or self.mode)
        self.request.write_text(json.dumps(self.data))

    def set_array(self, name, value):
        self.sets += 1
        self.assertEqual(value, [])

    def create(self, name, path, klass, factory):
        self.created += 1
        self.assertEqual((name, path, klass), (GFD.MOD, "/ZoneFPVThermal", self.klass))
        if self.create_hook: self.create_hook()
        return self.asset

    def save(self, asset, only_if_is_dirty):
        self.saved += 1
        if self.save_hook: self.save_hook()
        if self.write_file:
            self.source.write_bytes(b"new owned GFD fixture")
        self.registered = True
        return self.save_ok

    def load(self, path):
        self.loads += 1
        self.assertEqual(path, GFD.PACKAGE)
        return self.asset

    def run_author(self): return GFD.author(self.api, self.request)

    def failure(self, text=None):
        with self.assertRaises((RuntimeError, NS.MODULE.NamespaceError)) as caught:
            self.run_author()
        if text: self.assertIn(text, str(caught.exception))

    def test_import_is_inert_and_validate_never_creates_asset_or_ledger(self):
        self.make_request("ValidateOnly")
        result = self.run_author()
        self.assertEqual(result["state"], "gfd_validated_no_asset_written")
        self.assertEqual((self.created, self.saved, self.sets), (0, 0, 0))
        self.assertFalse(self.source.exists())
        self.assertFalse((self.attempt / "ownership.json").exists())

    def test_absent_only_author_has_exact_owned_ledger_and_preserves_all_inputs(self):
        before = {name: pin["sha256"] for name, pin in self.data["pins"].items()}
        result = self.run_author()
        self.assertEqual(result["state"], "sdk_gamefeaturedata_authored")
        self.assertEqual((self.created, self.saved, self.loads, self.sets), (1, 1, 1, 2))
        self.assertEqual(before, {name: self.digest(Path(pin["path"])) for name, pin in self.data["pins"].items()})
        ledger = json.loads((self.attempt / "ownership.json").read_text())
        self.assertTrue(ledger["absent_before"])
        self.assertEqual(ledger["source_sha256"], self.digest(self.source))
        self.assertFalse(result["runtime_installed"])

    def test_existing_physical_package_is_never_loaded_or_adopted(self):
        self.source.write_bytes(b"foreign")
        self.failure("Existing authoring output")
        self.assertEqual((self.created, self.loads, self.saved), (0, 0, 0))
        self.assertEqual(self.source.read_bytes(), b"foreign")

    def test_existing_registry_without_file_is_not_adopted(self):
        self.registered = True
        self.failure("no adoption")
        self.assertEqual(self.created, 0)

    def test_existing_sidecar_blocks_create(self):
        self.source.with_suffix(".uexp").write_bytes(b"foreign")
        self.failure("Existing authoring output")
        self.assertEqual(self.created, 0)

    def test_existing_result_intent_or_ledger_never_overwritten(self):
        for name in ["result.json", "intent.json", "ownership.json"]:
            with self.subTest(name=name):
                path = self.attempt / name
                path.write_bytes(b"foreign")
                self.failure("Existing authoring output")
                self.assertEqual(path.read_bytes(), b"foreign")
                path.unlink()
        self.assertEqual(self.created, 0)

    def test_duplicate_request_keys_rejected_before_sdk(self):
        self.request.write_text('{"schema":1,"schema":1}')
        self.failure("Duplicate evidence")
        self.assertEqual(self.calls, [])

    def test_unknown_request_field_or_bad_token_rejected(self):
        for change in [{"extra": True}, {"token": "manual"}, {"schema": True}, {"project": "other"}]:
            with self.subTest(change=change):
                self.request.write_text(json.dumps({**self.data, **change}))
                self.failure("Invalid fixed")
        self.assertEqual(self.calls, [])

    def test_retargeted_or_wrong_hash_pin_fails_before_sdk(self):
        for field, value in [("path", str(self.log)), ("sha256", "0" * 64)]:
            original = dict(self.data["pins"]["author"])
            self.data["pins"]["author"][field] = value
            self.request.write_text(json.dumps(self.data))
            self.failure("Protected authoring input changed")
            self.data["pins"]["author"] = original
        self.assertEqual(self.calls, [])

    def test_fixed_creation_and_original_asset_hashes_cannot_be_reauthorized_in_request(self):
        original = self.content / "Thermal" / next(iter(self.originals))
        original.write_bytes(b"changed")
        self.make_request()
        self.failure("Original thermal source asset changed")
        self.assertEqual(self.created, 0)

    def test_namespace_change_fails_before_factory_or_create(self):
        self.values["mount"] = "/Wrong"
        self.failure("Unexpected owned virtual mount")
        self.assertEqual(self.created, 0)

    def test_engine_mismatch_fails_before_create(self):
        self.api.SystemLibrary.get_engine_version = lambda: "5.6.0"
        self.failure("actual SDK UE5.5")
        self.assertEqual(self.created, 0)

    def test_loaded_class_mismatch_fails_before_factory(self):
        self.api.load_class = lambda outer, name: SimpleNamespace(get_path_name=lambda: "/Script/Engine.DataAsset")
        self.failure("Exact SDK GameFeatureData class unavailable")
        self.assertEqual(self.created, 0)

    def test_wrong_class_path_plugin_or_nonempty_defaults_rejected(self):
        for flag in ["bad_class", "bad_path", "bad_plugin", "bad_arrays"]:
            with self.subTest(flag=flag):
                setattr(self, flag, True)
                self.failure()
                setattr(self, flag, False)
                (self.attempt / "intent.json").unlink()
                (self.attempt / "result.json").unlink()
        self.assertEqual(self.saved, 0)

    def test_request_changed_during_create_cannot_save_or_commit_ownership(self):
        self.create_hook = lambda: self.request.write_text("{}")
        self.failure("Authoring request changed")
        self.assertEqual(self.saved, 0)
        self.assertFalse((self.attempt / "ownership.json").exists())

    def test_original_source_changed_during_create_cannot_save_or_commit(self):
        original = self.content / "Thermal" / next(iter(self.originals))
        self.create_hook = lambda: original.write_bytes(b"mutated")
        self.failure("Protected authoring input changed")
        self.assertEqual(self.saved, 0)

    def test_foreign_file_appears_during_create_not_overwritten(self):
        self.create_hook = lambda: self.source.write_bytes(b"concurrent foreign")
        self.failure("Existing authoring output")
        self.assertEqual(self.saved, 0)
        self.assertEqual(self.source.read_bytes(), b"concurrent foreign")

    def test_foreign_sidecar_appears_during_create_blocks_save(self):
        sidecar = self.source.with_suffix(".uexp")
        self.create_hook = lambda: sidecar.write_bytes(b"concurrent foreign sidecar")
        self.failure("Existing authoring output")
        self.assertEqual(self.saved, 0)
        self.assertEqual(sidecar.read_bytes(), b"concurrent foreign sidecar")

    def test_cook3_changed_during_create_blocks_save(self):
        self.create_hook = lambda: self.cooked_artifact.write_bytes(b"changed cook3")
        self.failure("Original cook3 artifact changed")
        self.assertEqual(self.saved, 0)
        self.assertFalse((self.attempt / "ownership.json").exists())

    def test_save_failure_keeps_intent_and_partial_file_without_success_ledger(self):
        self.save_ok = False
        self.failure("save failed")
        self.assertTrue(self.source.exists())
        self.assertTrue((self.attempt / "intent.json").exists())
        self.assertEqual(json.loads((self.attempt / "result.json").read_text())["state"], "gfd_authoring_failed")
        self.assertFalse((self.attempt / "ownership.json").exists())

    def test_no_saved_file_never_commits_ownership(self):
        self.write_file = False
        self.failure("Missing authoring input")
        self.assertFalse((self.attempt / "ownership.json").exists())

    def test_protected_source_changed_during_save_never_commits(self):
        self.save_hook = lambda: self.descriptor.write_text("changed")
        self.failure()
        self.assertFalse((self.attempt / "ownership.json").exists())

    def test_duplicate_attempt_after_success_cannot_rewrite_package_or_receipts(self):
        self.run_author()
        before = self.source.read_bytes()
        self.failure("Existing authoring output")
        self.assertEqual(self.source.read_bytes(), before)
        self.assertEqual(self.saved, 1)


if __name__ == "__main__":
    unittest.main()
