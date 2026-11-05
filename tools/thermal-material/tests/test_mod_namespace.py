"""Injected filesystem/SDK-query guards, not actual Unreal mount verification."""
import hashlib
import importlib.util
import io
import json
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

SOURCE = Path(__file__).resolve().parents[1] / "mod_namespace.py"
SPEC = importlib.util.spec_from_file_location("thermal_mod_namespace_fixture", SOURCE)
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class NamespaceTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.directory = Path(self.temp.name).resolve()
        self.project = self.directory / "SDK" / "Stalker2.uproject"
        self.project.parent.mkdir()
        self.project.write_text("{}", encoding="utf-8")
        self.root = self.project.parent / "Mods" / "ZoneFPVThermal"
        self.content = self.root / "Content"
        self.content.mkdir(parents=True)
        self.descriptor = self.root / "ZoneFPVThermal.uplugin"
        self.descriptor.write_text(json.dumps({"CanContainContent": True, "FriendlyName": "ZoneFPVThermal", "CreatedBy": ""}), encoding="utf-8")
        self.log = self.directory / "creation.log"
        self.log.write_text("official fixture creation", encoding="utf-8")
        self.receipt_path = self.directory / "receipt.json"
        self.receipt = {"schema": 1, "state": "official_mod_created", "creator": "GSCCreatePlainMod",
                        "absent_before": True, "exit_code": 0, "mod_name": "ZoneFPVThermal",
                        "project": str(self.project), "path": str(self.root), "descriptor": str(self.descriptor),
                        "descriptor_sha256": self.digest(self.descriptor), "creation_log": str(self.log),
                        "creation_log_sha256": self.digest(self.log)}
        self.write_receipt()
        self.calls = []
        self.hook = None
        self.values = {"project": str(self.project), "project_dir": str(self.project.parent),
                       "mods": str(self.root.parent), "descriptor": str(self.descriptor), "content": str(self.content),
                       "mount": "/ZoneFPVThermal/", "mounted": True, "enabled": ["PythonScriptPlugin", "ZoneFPVThermal"]}
        def query(key, *args):
            self.calls.append(key)
            if self.hook:
                self.hook(key)
            value = self.values[key]
            if isinstance(value, Exception):
                raise value
            return value
        self.api = SimpleNamespace(
            Paths=SimpleNamespace(get_project_file_path=lambda: query("project"),
                                  project_dir=lambda: query("project_dir"), project_mods_dir=lambda: query("mods"),
                                  convert_relative_path_to_full=lambda value: self.convert(value)),
            PluginBlueprintLibrary=SimpleNamespace(
                get_plugin_descriptor_file_path=lambda name: query("descriptor", name),
                get_plugin_content_dir=lambda name: query("content", name),
                get_plugin_mounted_asset_path=lambda name: query("mount", name),
                is_plugin_mounted=lambda name: query("mounted", name),
                get_enabled_plugin_names=lambda: query("enabled")))

    def tearDown(self):
        self.temp.cleanup()

    @staticmethod
    def digest(path):
        return hashlib.sha256(path.read_bytes()).hexdigest()

    def write_receipt(self):
        self.receipt_path.write_text(json.dumps(self.receipt), encoding="utf-8")

    def convert(self, value):
        self.calls.append("convert")
        return str(self.directory / value) if not Path(value).is_absolute() else value

    def validate(self, **kwargs):
        return MODULE.validate_owned_mod(self.api, str(self.receipt_path), str(self.project), **kwargs)

    def reject(self, message=None):
        with self.assertRaises(MODULE.NamespaceError) as caught:
            self.validate()
        if message:
            self.assertIn(message, str(caught.exception))

    def test_exact_owned_plugin_returns_canonical_namespace_without_writes(self):
        before = {path: self.digest(path) for path in (self.project, self.receipt_path, self.descriptor, self.log)}
        result = self.validate()
        self.assertEqual(result["content_dir"], str(self.content))
        self.assertEqual(result["mount_root"], "/ZoneFPVThermal")
        self.assertTrue(result["sdk_namespace_readback_verified"])
        self.assertFalse(result["cooked_game_mount_verified"])
        self.assertEqual(self.calls.count("descriptor"), 2)
        self.assertEqual(before, {path: self.digest(path) for path in before})

    def test_pending_or_unproven_creator_receipts_fail_before_sdk_callbacks(self):
        changes = [("state", "creation_requested"), ("creator", "CopiedPlugin"), ("absent_before", False),
                   ("absent_before", 1), ("exit_code", 1), ("exit_code", False), ("schema", True),
                   ("mod_name", "Other")]
        original = self.receipt.copy()
        for key, value in changes:
            with self.subTest(key=key, value=value):
                self.receipt = dict(original, **{key: value}); self.write_receipt()
                self.reject(); self.assertEqual(self.calls, [])

    def test_all_receipt_paths_and_hashes_are_required(self):
        original = self.receipt.copy()
        for key in ("project", "path", "descriptor", "descriptor_sha256", "creation_log", "creation_log_sha256"):
            with self.subTest(key=key):
                self.receipt = original.copy(); del self.receipt[key]; self.write_receipt()
                self.reject(); self.assertEqual(self.calls, [])

    def test_other_project_or_mod_path_cannot_be_adopted(self):
        foreign = self.directory / "Other.uproject"; foreign.write_text("{}")
        self.receipt["project"] = str(foreign); self.write_receipt(); self.reject("ownership path")
        self.assertEqual(self.calls, [])

    def test_receipt_traversal_alias_is_rejected_even_if_it_resolves_to_same_file(self):
        self.receipt["descriptor"] = str(self.root / "Content" / ".." / self.descriptor.name)
        self.write_receipt(); self.reject("absolute"); self.assertEqual(self.calls, [])

    def test_malformed_or_duplicate_receipt_is_rejected(self):
        for text in ("not json", "[]", '{"schema":1,"schema":1}'):
            with self.subTest(text=text):
                self.receipt_path.write_text(text); self.reject(); self.assertEqual(self.calls, [])

    def test_oversized_receipt_is_rejected(self):
        self.receipt_path.write_text(" " * 262145); self.reject("Oversized"); self.assertEqual(self.calls, [])

    def test_json_read_remains_bounded_if_file_grows_after_stat(self):
        requests = []
        class GrowingStream:
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def read(self, count):
                requests.append(count)
                return b"x" * count
        original = Path.open
        def open_file(path, *args, **kwargs):
            return GrowingStream() if path == self.receipt_path else original(path, *args, **kwargs)
        with patch.object(Path, "open", open_file):
            self.reject("Oversized")
        self.assertEqual(requests, [262145]); self.assertEqual(self.calls, [])

    def test_hashes_must_match_actual_descriptor_and_creation_log(self):
        original = self.receipt.copy()
        for key in ("descriptor_sha256", "creation_log_sha256"):
            for value in ("0" * 64, "not a hash"):
                with self.subTest(key=key, value=value):
                    self.receipt = dict(original, **{key: value}); self.write_receipt()
                    self.reject(); self.assertEqual(self.calls, [])

    def test_changed_descriptor_or_log_is_not_hidden_by_blank_createdby(self):
        self.descriptor.write_text(json.dumps({"CanContainContent": True, "FriendlyName": "ZoneFPVThermal", "CreatedBy": "copied"}))
        self.reject("hash mismatch"); self.assertEqual(self.calls, [])
        self.receipt["descriptor_sha256"] = self.digest(self.descriptor); self.write_receipt()
        self.log.write_text("changed"); self.reject("hash mismatch"); self.assertEqual(self.calls, [])

    def test_content_descriptor_semantics_are_required_even_with_updated_receipt_hash(self):
        self.descriptor.write_text(json.dumps({"CanContainContent": False, "FriendlyName": "ZoneFPVThermal"}))
        self.receipt["descriptor_sha256"] = self.digest(self.descriptor); self.write_receipt()
        self.reject("content-mod descriptor"); self.assertEqual(self.calls, [])

    def test_missing_content_is_not_created_or_adopted(self):
        self.content.rmdir(); self.reject(); self.assertFalse(self.content.exists()); self.assertEqual(self.calls, [])

    def test_symlinked_content_cannot_escape_owned_mod(self):
        other = self.directory / "ForeignContent"; other.mkdir(); self.content.rmdir()
        try:
            self.content.symlink_to(other, target_is_directory=True)
        except OSError:
            self.skipTest("Symlink creation unavailable")
        self.reject("Redirected"); self.assertEqual(self.calls, [])

    def test_resolved_content_redirect_fails_without_symlink_privileges(self):
        other = self.directory / "ForeignContent"; other.mkdir()
        original = Path.resolve
        def resolve(path, *args, **kwargs):
            return other if path == self.content else original(path, *args, **kwargs)
        with patch.object(Path, "resolve", resolve):
            self.reject("Redirected")
        self.assertEqual(self.calls, [])

    def test_pathlib_inputs_are_explicit_paths_too(self):
        result = MODULE.validate_owned_mod(self.api, self.receipt_path, self.project)
        self.assertEqual(result["content_dir"], str(self.content))

    def test_missing_query_api_fails_closed(self):
        del self.api.PluginBlueprintLibrary.get_plugin_mounted_asset_path
        self.reject("API unavailable"); self.assertEqual(self.calls, [])

    def test_engine_relative_paths_use_unreal_converter(self):
        for key in ("project", "project_dir", "mods", "descriptor", "content"):
            self.values[key] = str(Path(self.values[key]).relative_to(self.directory))
        self.assertEqual(self.validate()["content_dir"], str(self.content))
        self.assertEqual(self.calls.count("convert"), 10)

    def test_each_exact_sdk_path_must_match_the_owned_project_or_mod(self):
        original = self.values.copy()
        for key, value in (("project", str(self.descriptor)), ("project_dir", str(self.directory)),
                           ("mods", str(self.directory)), ("descriptor", str(self.project)),
                           ("content", str(self.directory))):
            with self.subTest(key=key):
                self.values = dict(original, **{key: value}); self.reject("ownership path")

    def test_duplicate_named_plugin_under_plugins_cannot_borrow_mod_receipt(self):
        other = self.project.parent / "Plugins/ZoneFPVThermal"; other.mkdir(parents=True)
        duplicate = other / self.descriptor.name; duplicate.write_bytes(self.descriptor.read_bytes())
        self.values["descriptor"] = str(duplicate); self.reject("ownership path")

    def test_foreign_or_ambiguous_virtual_mounts_are_rejected(self):
        for value in (None, "", "/Game", "/Other", "/ZoneFPVThermal/Extra", "/ZoneFPVThermal//", 1):
            with self.subTest(value=value):
                self.values["mount"] = value; self.reject("virtual mount")

    def test_mount_without_trailing_slash_is_canonical(self):
        self.values["mount"] = "/ZoneFPVThermal"; self.assertEqual(self.validate()["mount_root"], "/ZoneFPVThermal")

    def test_disabled_or_not_mounted_never_grants_namespace(self):
        for value in (False, 1, "true"):
            with self.subTest(mounted=value):
                self.values["mounted"] = value; self.reject("not enabled and mounted")
        self.values["mounted"] = True; self.values["enabled"] = ["Other"]
        self.reject("not enabled and mounted")

    def test_enabled_query_cannot_be_a_string_or_unbounded_iterable(self):
        for value in ("ZoneFPVThermal", None, [1, "ZoneFPVThermal"], ["ZoneFPVThermal"] * 4097):
            with self.subTest(value_type=type(value).__name__):
                self.values["enabled"] = value; self.reject()

    def test_throwing_query_is_a_clear_failure(self):
        self.values["descriptor"] = RuntimeError("native query failed"); self.reject("readback failed")

    def test_second_snapshot_catches_mount_change(self):
        def change(key):
            if key == "descriptor" and self.calls.count(key) == 2:
                self.values["mount"] = "/Other"
        self.hook = change; self.reject("virtual mount")

    def test_descriptor_changed_during_queries_cannot_return_stale_proof(self):
        def change(key):
            if key == "enabled": self.descriptor.write_text("{}")
        self.hook = change; self.reject("evidence changed")

    def test_receipt_digest_binds_exact_bytes_that_were_parsed(self):
        confirmed = self.receipt_path.read_bytes()
        self.receipt["state"] = "creation_requested"; self.write_receipt()
        original = Path.open; reads = []
        def transient_open(path, *args, **kwargs):
            if path == self.receipt_path and not reads:
                reads.append(True); return io.BytesIO(confirmed)
            return original(path, *args, **kwargs)
        with patch.object(Path, "open", transient_open):
            self.reject("evidence changed")

    def test_descriptor_digest_binds_exact_semantics_that_were_parsed(self):
        confirmed = self.descriptor.read_bytes()
        self.descriptor.write_text(json.dumps({"CanContainContent": False, "FriendlyName": "ZoneFPVThermal"}))
        self.receipt["descriptor_sha256"] = self.digest(self.descriptor); self.write_receipt()
        original = Path.open; reads = []
        def transient_open(path, *args, **kwargs):
            if path == self.descriptor and not reads:
                reads.append(True); return io.BytesIO(confirmed)
            return original(path, *args, **kwargs)
        with patch.object(Path, "open", transient_open):
            self.reject("hash mismatch")

    def test_receipt_or_log_changed_during_queries_invalidates_proof(self):
        def change(key):
            if key == "enabled": self.log.write_text("new log")
        self.hook = change; self.reject("evidence changed")
        self.hook = None; self.log.write_text("official fixture creation")
        def change_receipt(key):
            if key == "enabled": self.receipt_path.write_text("{}")
        self.hook = change_receipt; self.reject("evidence changed")

    def test_explicit_names_reject_traversal_separators_and_device_names(self):
        for name in ("../ZoneFPVThermal", "Other/Mod", "A B", "CON", "LPT1", "", "A" * 65):
            with self.subTest(name=name), self.assertRaises(MODULE.NamespaceError):
                self.validate(mod_name=name)
        self.assertEqual(self.calls, [])

    def test_explicit_receipt_and_project_inputs_cannot_be_relative(self):
        with self.assertRaises(MODULE.NamespaceError):
            MODULE.validate_owned_mod(self.api, "receipt.json", str(self.project))
        with self.assertRaises(MODULE.NamespaceError):
            MODULE.validate_owned_mod(self.api, str(self.receipt_path), "Stalker2.uproject")
        self.assertEqual(self.calls, [])


if __name__ == "__main__":
    unittest.main()
