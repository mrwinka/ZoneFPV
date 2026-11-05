"""Mocked UE/temporary-file contracts, never an engine compiler or pixel test."""
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import sys
from types import SimpleNamespace
import unittest
from unittest.mock import patch

DIRECTORY = Path(__file__).resolve().parent
SOURCE = DIRECTORY.parent / "author_encoder.py"
NAMESPACE_SPEC = importlib.util.spec_from_file_location("encoder_namespace_fixture", DIRECTORY / "test_mod_namespace.py")
NAMESPACE_FIXTURE = importlib.util.module_from_spec(NAMESPACE_SPEC)
NAMESPACE_SPEC.loader.exec_module(NAMESPACE_FIXTURE)


class EditorObject:
    def __init__(self):
        self.properties = {}

    def set_editor_property(self, name, value):
        self.properties[name] = value

    def get_editor_property(self, name):
        return self.properties[name]


class Material(EditorObject):
    pass


class VectorParameter(EditorObject):
    pass


class Constant(EditorObject):
    pass


class Color:
    def __init__(self, r, g, b, a):
        self.r, self.g, self.b, self.a = r, g, b, a


class ClassPath:
    def __init__(self, value):
        self.package_name, _, self.asset_name = value.rpartition(".")


class AssetData:
    def __init__(self, package="/ZoneFPVThermal/Thermal/M_ThermalEncoder",
                 name="M_ThermalEncoder", class_path="/Script/Engine.Material", valid=True):
        self.package_name = package
        self.package_path = "/ZoneFPVThermal/Thermal"
        self.asset_name = name
        self.asset_class_path = ClassPath(class_path)
        self.valid = valid

    def is_valid(self):
        return self.valid

    def is_redirector(self):
        return False

    def get_editor_property(self, name):
        return getattr(self, name)


class EncoderTests(unittest.TestCase):
    # Reuse only filesystem/query fixture setup, not the helper's test cases.
    digest = staticmethod(NAMESPACE_FIXTURE.NamespaceTests.digest)
    write_receipt = NAMESPACE_FIXTURE.NamespaceTests.write_receipt
    convert = NAMESPACE_FIXTURE.NamespaceTests.convert

    def setUp(self):
        NAMESPACE_FIXTURE.NamespaceTests.setUp(self)
        self.events = []
        self.material = Material()
        self.nodes = []
        self.connections = {}
        self.exists = False
        self.scan_registers = True
        self.scan_calls = []
        self.registry_rows = None
        self.loads = 0
        self.loaded = self.material
        self.creates = self.deletes = self.saves = self.compiles = 0
        self.usage_applies = True
        self.usage_return = False
        self.fail_pin = None
        self.pin_mode = "none"
        self.pin_queries = 0
        self.save_ok = True
        self.write_asset = True
        self.write_bytes = b"fixture editor bytes, not a real Unreal package"
        self.recompile_hook = None
        self.create_hook = None
        self.bad_vector = None
        self.vector_names = ["EncodedTemperature"]
        self.texture_names = []
        self.extra_expression = False
        self.source_file = self.content / "Thermal/M_ThermalEncoder.uasset"
        self.ledger_file = self.project.parent / "Saved/ZoneFPVThermal/asset-ownership.json"
        self.engine = "5.5.4-mocked"

        def create_asset(name, package, cls, factory):
            self.assertEqual((name, package, cls), ("M_ThermalEncoder", "/ZoneFPVThermal/Thermal", Material))
            self.events.append("create"); self.creates += 1
            if self.create_hook:
                self.create_hook()
            return self.material

        def delete(material):
            self.assertIs(material, self.material)
            self.events.append("delete"); self.deletes += 1
            self.nodes.clear(); self.connections.clear()

        def expression(material, cls, x, y):
            self.assertIs(material, self.material)
            node = cls(); self.nodes.append(node)
            return node

        def usage(material, requested):
            self.assertEqual(requested, "skeletal")
            material.properties["used_with_skeletal_mesh"] = self.usage_applies
            return self.usage_return

        def connect(node, output, prop):
            self.assertEqual(output, "")
            self.assertIn(node, self.nodes)
            self.connections[prop] = node
            return prop != self.fail_pin

        def recompile(material):
            self.compiles += 1
            if self.recompile_hook:
                self.recompile_hook()

        def vector_default(material, name):
            self.assertEqual(name, "EncodedTemperature")
            return self.bad_vector or next(node.get_editor_property("default_value") for node in self.nodes
                                           if isinstance(node, VectorParameter))

        def pin(material, prop):
            self.pin_queries += 1
            if self.pin_mode == "throw":
                raise RuntimeError("no active material editor")
            if self.pin_mode == "wrong" and prop == "BASE_COLOR":
                return object()
            if self.pin_mode == "normal" and prop == "NORMAL":
                return self.nodes[0]
            return self.connections.get(prop) if self.pin_mode in ("match", "normal") else None

        def save(material, only_if_is_dirty):
            self.assertFalse(only_if_is_dirty)
            self.events.append("save"); self.saves += 1
            if self.save_ok and self.write_asset:
                self.source_file.parent.mkdir(parents=True, exist_ok=True)
                self.source_file.write_bytes(self.write_bytes)
                self.exists = True
            return self.save_ok

        def scan(paths, force_rescan=False, ignore_deny_list_scan_filters=False):
            self.scan_calls.append((list(paths), force_rescan, ignore_deny_list_scan_filters))
            if self.scan_registers and self.source_file.is_file():
                self.exists = True

        def asset_rows(package_name, include_only_on_disk_assets=False, skip_ar_filtered_assets=True):
            self.assertEqual(str(package_name), "/ZoneFPVThermal/Thermal/M_ThermalEncoder")
            self.assertTrue(include_only_on_disk_assets)
            return self.registry_rows if self.registry_rows is not None else [AssetData()] if self.exists else []

        def load_asset(path):
            self.assertEqual(path, "/ZoneFPVThermal/Thermal/M_ThermalEncoder")
            self.loads += 1
            return self.loaded

        fake = self.api
        fake.SystemLibrary = SimpleNamespace(get_engine_version=lambda: self.engine)
        fake.Name = str; fake.LinearColor = Color; fake.Material = Material
        fake.MaterialFactoryNew = lambda: object()
        fake.MaterialExpressionVectorParameter = VectorParameter
        fake.MaterialExpressionConstant = Constant
        fake.MaterialDomain = SimpleNamespace(MD_SURFACE="surface")
        fake.MaterialShadingModel = SimpleNamespace(MSM_DEFAULT_LIT="default_lit")
        fake.BlendMode = SimpleNamespace(BLEND_OPAQUE="opaque")
        fake.MaterialUsage = SimpleNamespace(MATUSAGE_SKELETAL_MESH="skeletal")
        fake.MaterialProperty = SimpleNamespace(**{"MP_" + name: name for name in
                                                 ("BASE_COLOR", "ROUGHNESS", "SPECULAR", "METALLIC", "EMISSIVE_COLOR", "NORMAL")})
        fake.AssetRegistryHelpers = SimpleNamespace(get_asset_registry=lambda: SimpleNamespace(
            scan_paths_synchronous=scan, scan_files_synchronous=scan,
            get_assets_by_package_name=asset_rows))
        fake.AssetToolsHelpers = SimpleNamespace(get_asset_tools=lambda: SimpleNamespace(create_asset=create_asset))
        fake.EditorAssetLibrary = SimpleNamespace(
            does_asset_exist=lambda _: self.exists, does_directory_exist=lambda _: True,
            make_directory=lambda _: True, load_asset=load_asset, save_loaded_asset=save)
        fake.MaterialEditingLibrary = SimpleNamespace(
            set_material_usage=usage, delete_all_material_expressions=delete,
            create_material_expression=expression, connect_material_property=connect,
            recompile_material=recompile, get_material_default_vector_parameter_value=vector_default,
            get_num_material_expressions=lambda _: len(self.nodes) + int(self.extra_expression),
            get_vector_parameter_names=lambda _: self.vector_names,
            get_texture_parameter_names=lambda _: self.texture_names,
            get_material_property_input_node=pin)
        self.environment = patch.dict(os.environ, {
            "ZONEFPV_THERMAL_PROJECT_PATH": str(self.project),
            "ZONEFPV_THERMAL_PACKAGE_ROOT": "/ZoneFPVThermal/Thermal",
            "ZONEFPV_THERMAL_OFFICIAL_MOD_RECEIPT": str(self.receipt_path),
            "ZONEFPV_THERMAL_BUILD_TOKEN": "encoder-fixture"})
        self.environment.start()
        self.module_patch = patch.dict(sys.modules, {"unreal": fake}); self.module_patch.start()
        spec = importlib.util.spec_from_file_location("thermal_encoder_fixture", SOURCE)
        self.module = importlib.util.module_from_spec(spec); spec.loader.exec_module(self.module)

    def tearDown(self):
        self.module_patch.stop(); self.environment.stop()
        self.temp.cleanup()

    def write_ledger(self, **changes):
        ledger = {"schema": 1, "created_by": "ZoneFPV thermal material authoring",
                  "project": str(self.project), "assets": [self.module.ASSET_PATH]}
        ledger.update(changes)
        self.ledger_file.parent.mkdir(parents=True, exist_ok=True)
        self.ledger_file.write_text(json.dumps(ledger))

    def seed_physical_asset(self):
        self.source_file.parent.mkdir(parents=True, exist_ok=True)
        self.source_file.write_bytes(b"existing owned source package, not a real uasset")

    def reject_without_mutation(self):
        with self.assertRaises(Exception):
            self.module.author()
        self.assertEqual((self.creates, self.deletes, self.saves), (0, 0, 0))

    def test_default_lit_encoder_graph_keeps_normal_unconnected_and_uses_no_textures(self):
        result = self.module.author()
        self.assertEqual(result["state"], "editor_encoder_asset_authored")
        self.assertEqual(result["material"], "/ZoneFPVThermal/Thermal/M_ThermalEncoder.M_ThermalEncoder")
        self.assertEqual(self.material.properties, {
            "material_domain": "surface", "shading_model": "default_lit", "blend_mode": "opaque",
            "tangent_space_normal": True, "two_sided": False, "use_material_attributes": False,
            "used_with_skeletal_mesh": True})
        self.assertEqual(len(self.nodes), 3)
        self.assertEqual(set(self.connections), {"BASE_COLOR", "ROUGHNESS", "SPECULAR", "METALLIC", "EMISSIVE_COLOR"})
        self.assertIsInstance(self.connections["BASE_COLOR"], VectorParameter)
        color = self.connections["BASE_COLOR"].get_editor_property("default_value")
        self.assertEqual((color.r, color.g, color.b, color.a), (.65, .0625, .9375, 1.0))
        self.assertEqual(self.connections["ROUGHNESS"].get_editor_property("r"), .9)
        for prop in ("SPECULAR", "METALLIC", "EMISSIVE_COLOR"):
            self.assertEqual(self.connections[prop].get_editor_property("r"), 0)
        self.assertNotIn("NORMAL", self.connections)
        self.assertEqual(result["normal_texture_dependencies"], [])
        self.assertEqual((self.creates, self.deletes, self.compiles, self.saves), (1, 1, 1, 1))
        self.assertTrue(result["skeletal_usage_readback_verified"])
        self.assertTrue(result["connection_acknowledgements_verified"])
        self.assertFalse(result["independent_pin_readback"]["verified"])
        self.assertFalse(result["ue_material_compile_verified"])
        self.assertFalse(result["ue_cook_succeeded"])
        self.assertFalse(result["game_compatibility_verified"])
        self.assertFalse(result["live_visual_qa_verified"])
        self.assertEqual(result["source_material_sha256"], hashlib.sha256(self.source_file.read_bytes()).hexdigest())
        self.assertIn("masked", result["unsupported_material_policy"])
        self.assertIn("hair", result["unsupported_material_policy"])

    def test_usage_false_and_none_return_are_valid_if_flag_readback_succeeds(self):
        for returned in (False, None, True):
            with self.subTest(returned=returned):
                self.usage_return = returned
                self.assertIs(self.module.author()["usage_needs_recompile_return"], returned)

    def test_failed_skeletal_usage_readback_prevents_graph_save(self):
        self.usage_applies = False
        with self.assertRaisesRegex(RuntimeError, "Skeletal-mesh usage failed"):
            self.module.author()
        self.assertEqual(self.saves, 0); self.assertEqual(self.nodes, [])

    def test_exact_official_receipt_mount_is_required_before_material_mutation(self):
        self.values["mount"] = "/Game"
        self.reject_without_mutation()

    def test_changed_descriptor_and_unmounted_plugin_fail_before_material_mutation(self):
        self.descriptor.write_text("{}")
        self.reject_without_mutation()
        self.receipt["descriptor_sha256"] = self.digest(self.descriptor); self.write_receipt()
        self.values["mounted"] = False
        self.reject_without_mutation()

    def test_missing_explicit_project_or_receipt_cannot_fall_back_to_game(self):
        for key in ("ZONEFPV_THERMAL_PROJECT_PATH", "ZONEFPV_THERMAL_OFFICIAL_MOD_RECEIPT"):
            with self.subTest(key=key), patch.dict(os.environ, {key: ""}):
                self.reject_without_mutation()

    def test_package_override_foreign_project_and_engine_version_fail_closed(self):
        with patch.dict(os.environ, {"ZONEFPV_THERMAL_PACKAGE_ROOT": "/Game/ZoneFPV/Thermal"}):
            self.reject_without_mutation()
        with patch.dict(os.environ, {"ZONEFPV_THERMAL_PROJECT_PATH": str(self.directory / "Other.uproject")}):
            self.reject_without_mutation()
        self.engine = "5.6.0"; self.reject_without_mutation()

    def test_missing_named_enum_or_required_api_cannot_guess_or_mutate(self):
        del self.api.MaterialUsage.MATUSAGE_SKELETAL_MESH
        self.reject_without_mutation()
        self.api.MaterialUsage.MATUSAGE_SKELETAL_MESH = "skeletal"
        del self.api.MaterialEditingLibrary.set_material_usage
        self.reject_without_mutation()

    def test_existing_unmanaged_encoder_is_never_adopted(self):
        self.exists = True
        self.reject_without_mutation()

    def test_unregistered_existing_physical_package_is_not_overwritten(self):
        self.source_file.parent.mkdir(parents=True)
        self.source_file.write_bytes(b"foreign source package")
        self.reject_without_mutation()
        self.assertEqual(self.source_file.read_bytes(), b"foreign source package")

    def test_existing_owned_asset_reuses_exact_material_and_preserves_pp_ledger(self):
        self.exists = True
        self.seed_physical_asset()
        both = ["/ZoneFPVThermal/Thermal/M_PP_ThermalComposite", self.module.ASSET_PATH]
        self.write_ledger(assets=both)
        before = self.ledger_file.read_bytes()
        self.module.author()
        self.assertEqual(self.creates, 0)
        self.assertEqual(self.ledger_file.read_bytes(), before)

    def test_new_encoder_is_added_without_removing_existing_pp_ownership(self):
        pp = "/ZoneFPVThermal/Thermal/M_PP_ThermalComposite"
        self.write_ledger(assets=[pp])
        self.module.author()
        self.assertEqual(json.loads(self.ledger_file.read_text())["assets"], [pp, self.module.ASSET_PATH])

    def test_owned_load_failure_is_not_recreated(self):
        self.exists = True; self.loaded = None; self.write_ledger()
        self.seed_physical_asset()
        self.reject_without_mutation()

    def test_owned_physical_asset_initially_missing_from_registry_is_scanned_and_loaded(self):
        self.seed_physical_asset(); self.write_ledger()
        self.assertFalse(self.exists)
        result = self.module.author()
        self.assertEqual((self.creates, self.loads, self.deletes, self.saves), (0, 1, 1, 1))
        self.assertTrue(self.scan_calls)
        self.assertTrue(all(call[1] is True and call[2] is False for call in self.scan_calls))
        for paths, _, _ in self.scan_calls:
            self.assertTrue(all(path in ("/ZoneFPVThermal/Thermal", str(self.source_file), self.source_file.as_posix()) for path in paths))
        self.assertEqual(result["asset_discovery_sha256"], self.digest(SOURCE.parent / "asset_discovery.py"))

    def test_owned_physical_asset_still_missing_after_scan_never_calls_create(self):
        self.seed_physical_asset(); self.write_ledger(); self.scan_registers = False
        self.reject_without_mutation()
        self.assertEqual(self.loads, 0)
        self.assertEqual(self.source_file.read_bytes(), b"existing owned source package, not a real uasset")

    def test_registry_entry_without_physical_file_never_calls_create_or_load(self):
        self.exists = True; self.write_ledger()
        self.reject_without_mutation()
        self.assertEqual(self.loads, 0)

    def test_wrong_or_invalid_discovered_asset_metadata_never_rebuilds(self):
        self.seed_physical_asset(); self.write_ledger()
        wrong = [AssetData(package="/Game/Foreign"), AssetData(name="Other"),
                 AssetData(class_path="/Script/Engine.MaterialInstanceConstant"), AssetData(valid=False)]
        for row in wrong:
            with self.subTest(row=row.__dict__):
                self.exists = False; self.registry_rows = [row]
                self.reject_without_mutation()
                self.assertEqual(self.loads, 0)

    def test_ambiguous_or_empty_discovery_inventory_never_rebuilds(self):
        self.seed_physical_asset(); self.write_ledger()
        for rows in ([], [AssetData(), AssetData()]):
            with self.subTest(count=len(rows)):
                self.registry_rows = rows
                self.reject_without_mutation()
                self.assertEqual(self.loads, 0)

    def test_missing_scanner_api_cannot_recreate_an_owned_physical_package(self):
        self.seed_physical_asset(); self.write_ledger()
        del self.api.AssetRegistryHelpers.get_asset_registry
        self.reject_without_mutation()
        self.assertEqual(self.loads, 0)

    def test_malformed_duplicate_and_wrong_project_ledgers_are_rejected(self):
        for text in ("[]", "not json", '{"schema":1,"schema":1}'):
            self.ledger_file.parent.mkdir(parents=True, exist_ok=True)
            self.ledger_file.write_text(text)
            self.reject_without_mutation()
        self.write_ledger(project=str(self.directory / "Other.uproject"))
        self.reject_without_mutation()

    def test_ledger_race_does_not_overwrite_new_foreign_record(self):
        self.create_hook = lambda: self.write_ledger(assets=["/Game/Foreign"])
        with self.assertRaisesRegex(RuntimeError, "ledger changed"):
            self.module.author()
        self.assertEqual(json.loads(self.ledger_file.read_text())["assets"], ["/Game/Foreign"])
        self.assertEqual((self.deletes, self.saves), (0, 0))

    def test_nested_source_redirect_fails_without_symlink_privileges(self):
        original = Path.resolve
        def resolve(path, *args, **kwargs):
            return self.directory / "Foreign.uasset" if path == self.source_file else original(path, *args, **kwargs)
        with patch.object(Path, "resolve", resolve):
            self.reject_without_mutation()

    def test_each_connection_failure_stops_before_recompile_and_save(self):
        for prop in ("BASE_COLOR", "ROUGHNESS", "SPECULAR", "METALLIC", "EMISSIVE_COLOR"):
            with self.subTest(prop=prop):
                self.fail_pin = prop
                with self.assertRaisesRegex(RuntimeError, "Could not connect encoder"):
                    self.module.author()
                self.assertEqual((self.compiles, self.saves), (0, 0))

    def test_property_usage_and_custom_primitive_mutations_prevent_save(self):
        for name in ("material_domain", "shading_model", "blend_mode", "tangent_space_normal", "two_sided", "use_material_attributes", "used_with_skeletal_mesh"):
            with self.subTest(property=name):
                self.recompile_hook = lambda name=name: self.material.properties.__setitem__(name, "changed")
                with self.assertRaises(RuntimeError): self.module.author()
                self.assertEqual(self.saves, 0)
        self.recompile_hook = lambda: self.nodes[0].properties.__setitem__("use_custom_primitive_data", True)
        with self.assertRaisesRegex(RuntimeError, "custom primitive"):
            self.module.author()
        self.assertEqual(self.saves, 0)

    def test_every_vector_channel_requires_finite_correct_parameter_readback(self):
        for channel in range(4):
            for value in (float("nan"), float("inf"), .123):
                with self.subTest(channel=channel, value=value):
                    values = list(self.module.ENCODED_DEFAULT); values[channel] = value
                    self.bad_vector = Color(*values)
                    with self.assertRaises(RuntimeError): self.module.author()
                    self.assertEqual(self.saves, 0)

    def test_constant_node_parameter_name_and_expression_inventory_readbacks(self):
        hooks = [lambda: self.nodes[0].properties.__setitem__("parameter_name", "Other"),
                 lambda: self.nodes[0].properties.__setitem__("default_value", Color(0,0,0,1)),
                 lambda: self.nodes[1].properties.__setitem__("r", float("nan")),
                 lambda: self.nodes[2].properties.__setitem__("r", .2)]
        for hook in hooks:
            with self.subTest(hook=hook):
                self.recompile_hook = hook
                with self.assertRaises(RuntimeError): self.module.author()
                self.assertEqual(self.saves, 0)
        self.recompile_hook = None; self.extra_expression = True
        with self.assertRaisesRegex(RuntimeError, "expression count"): self.module.author()
        self.extra_expression = False; self.vector_names = ["Other"]
        with self.assertRaisesRegex(RuntimeError, "vector parameter inventory"): self.module.author()
        self.vector_names = ["EncodedTemperature"]; self.texture_names = ["NormalMap"]
        with self.assertRaisesRegex(RuntimeError, "texture parameter"): self.module.author()
        self.assertEqual(self.saves, 0)

    def test_optional_ui_only_getter_does_not_fabricate_verification_or_block_commandlet(self):
        for mode in ("none", "throw"):
            with self.subTest(mode=mode):
                self.pin_mode = mode
                result = self.module.author()
                self.assertFalse(result["independent_pin_readback"]["verified"])
        del self.api.MaterialEditingLibrary.get_material_property_input_node
        self.assertFalse(self.module.author()["independent_pin_readback"]["verified"])

    def test_available_independent_pin_readback_reports_match_but_not_shader_compile(self):
        self.pin_mode = "match"
        result = self.module.author()
        self.assertTrue(result["independent_pin_readback"]["verified"])
        self.assertEqual(self.pin_queries, 6)
        self.assertFalse(result["ue_material_compile_verified"])

    def test_contradictory_pin_or_normal_connection_prevents_save(self):
        for mode in ("wrong", "normal"):
            with self.subTest(mode=mode):
                self.pin_mode = mode
                with self.assertRaises(RuntimeError): self.module.author()
                self.assertEqual(self.saves, 0)

    def test_namespace_mutation_during_recompile_prevents_save(self):
        self.recompile_hook = lambda: self.values.__setitem__("mounted", False)
        with self.assertRaises(RuntimeError): self.module.author()
        self.assertEqual(self.saves, 0)

    def test_discovery_helper_hash_change_prevents_save(self):
        original = self.module.digest
        calls = []
        def digest(path):
            if Path(path).name == "asset_discovery.py":
                calls.append(path)
                return original(path) if len(calls) == 1 else "0" * 64
            return original(path)
        with patch.object(self.module, "digest", digest):
            with self.assertRaisesRegex(RuntimeError, "discovery helper changed"):
                self.module.author()
        self.assertEqual(self.saves, 0)

    def test_save_false_and_true_without_file_never_report_authored(self):
        self.save_ok = False
        with self.assertRaisesRegex(RuntimeError, "Could not save"): self.module.author()
        self.save_ok = True; self.write_asset = False
        with self.assertRaisesRegex(RuntimeError, "absent or redirected"): self.module.author()
        self.write_asset = True; self.write_bytes = b""
        with self.assertRaisesRegex(RuntimeError, "absent or redirected"): self.module.author()


if __name__ == "__main__":
    unittest.main()
