"""Injected authoring contracts; no engine, runtime holder or GC test."""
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
SOURCE = DIRECTORY.parent / "author_holder.py"
NS_SPEC = importlib.util.spec_from_file_location("holder_namespace_fixture", DIRECTORY / "test_mod_namespace.py")
NS = importlib.util.module_from_spec(NS_SPEC)
NS_SPEC.loader.exec_module(NS)


class EditorObject:
    def __init__(self): self.properties = {}
    def get_editor_property(self, name): return self.properties[name]
    def set_editor_property(self, name, value): self.properties[name] = value


class PrimaryDataAsset(EditorObject):
    pass


class MaterialInterface:
    pass


class Array(list):
    def __init__(self, element_type):
        super().__init__(); self.element_type = element_type
    def resize(self, size):
        self[:] = [None] * size


class Pin:
    def __init__(self, text): self.text = text
    def export_text(self): return self.text


class Blueprint(EditorObject):
    def get_path_name(self):
        return "/ZoneFPVThermal/Thermal/BP_ThermalRetentionHolder.BP_ThermalRetentionHolder"


class Generated:
    def __init__(self):
        self.path = "/ZoneFPVThermal/Thermal/BP_ThermalRetentionHolder.BP_ThermalRetentionHolder_C"
    def get_path_name(self): return self.path


class CDO(PrimaryDataAsset):
    def __init__(self, owner):
        super().__init__(); self.owner = owner
    def get_class(self): return self.owner.generated
    def get_editor_property(self, name):
        value = super().get_editor_property(name)
        return self.owner.bad_refs if self.owner.bad_refs is not None else value


class HolderTests(unittest.TestCase):
    digest = staticmethod(NS.NamespaceTests.digest)
    write_receipt = NS.NamespaceTests.write_receipt
    convert = NS.NamespaceTests.convert

    def setUp(self):
        NS.NamespaceTests.setUp(self)
        self.source = self.content / "Thermal/BP_ThermalRetentionHolder.uasset"
        self.ledger = self.project.parent / "Saved/ZoneFPVThermal/asset-ownership.json"
        self.blueprint = Blueprint(); self.generated = Generated(); self.cdo = CDO(self)
        self.existing = False; self.scan_registers = True; self.rows = None
        self.creates = self.loads = self.adds = self.compiles = self.saves = 0
        self.scans = []; self.member_options = []
        self.object_pin = '(PinCategory="object",PinSubCategoryObject="/Script/Engine.MaterialInterface",ContainerType=None)'
        self.array_pin = '(PinCategory="object",PinSubCategoryObject="/Script/Engine.MaterialInterface",ContainerType=Array)'
        self.add_ok = True; self.compile_ok = True; self.save_ok = True; self.write_file = True
        self.package_bytes = b"fixture Blueprint package, not a real uasset"
        self.bad_refs = None; self.compile_hook = None; self.create_hook = None

        def create(path, parent):
            self.assertEqual(path, "/ZoneFPVThermal/Thermal/BP_ThermalRetentionHolder")
            self.assertIs(parent, PrimaryDataAsset)
            self.creates += 1
            if self.create_hook: self.create_hook()
            return self.blueprint

        def scan(paths, force_rescan=False):
            self.scans.append((paths, force_rescan))
            if self.scan_registers and self.source.is_file(): self.existing = True

        def query(path, include_only_on_disk_assets=False):
            self.assertEqual(str(path), "/ZoneFPVThermal/Thermal/BP_ThermalRetentionHolder")
            self.assertTrue(include_only_on_disk_assets)
            return self.rows if self.rows is not None else [self.row()]

        def add(blueprint, name, pin):
            self.assertIs(blueprint, self.blueprint)
            self.assertEqual(name, "RetainedMaterials")
            self.assertEqual(pin.export_text(), self.array_pin)
            self.adds += 1
            return self.add_ok

        def option(blueprint, name, value):
            self.assertIs(blueprint, self.blueprint)
            self.assertEqual(name, "RetainedMaterials"); self.assertIs(value, False)
            self.member_options.append(value)

        def compile_blueprint(blueprint):
            self.assertIs(blueprint, self.blueprint)
            self.compiles += 1
            if self.compile_hook: self.compile_hook()

        def save(blueprint, only_if_is_dirty):
            self.assertIs(blueprint, self.blueprint); self.assertIs(only_if_is_dirty, False)
            self.saves += 1
            if self.save_ok and self.write_file:
                self.source.parent.mkdir(parents=True, exist_ok=True)
                self.source.write_bytes(self.package_bytes); self.existing = True
            return self.save_ok

        def load(path): self.loads += 1; return self.blueprint

        fake = self.api
        fake.SystemLibrary = SimpleNamespace(get_engine_version=lambda: "5.5.4-mocked")
        fake.Name = str; fake.PrimaryDataAsset = PrimaryDataAsset; fake.MaterialInterface = MaterialInterface
        fake.Blueprint = Blueprint; fake.Array = Array
        fake.get_default_object = lambda generated: self.cdo
        fake.AssetRegistryHelpers = SimpleNamespace(get_asset_registry=lambda: SimpleNamespace(
            scan_paths_synchronous=scan, get_assets_by_package_name=query))
        fake.EditorAssetLibrary = SimpleNamespace(does_asset_exist=lambda _: self.existing,
            load_asset=load, save_loaded_asset=save)
        fake.BlueprintEditorLibrary = SimpleNamespace(
            create_blueprint_asset_with_parent=create,
            get_object_reference_type=lambda cls: Pin(self.object_pin),
            get_array_type=lambda pin: Pin(self.array_pin),
            add_member_variable=add, compile_blueprint=compile_blueprint,
            generated_class=lambda _: self.generated if self.compile_ok else None,
            set_blueprint_variable_instance_editable=option,
            set_blueprint_variable_expose_on_spawn=option,
            set_blueprint_variable_expose_to_cinematics=option)
        self.environment = patch.dict(os.environ, {
            "ZONEFPV_THERMAL_PROJECT_PATH": str(self.project),
            "ZONEFPV_THERMAL_OFFICIAL_MOD_RECEIPT": str(self.receipt_path),
            "ZONEFPV_THERMAL_PACKAGE_ROOT": "/ZoneFPVThermal/Thermal",
            "ZONEFPV_THERMAL_BUILD_TOKEN": "holder-fixture"})
        self.environment.start()
        self.module_patch = patch.dict(sys.modules, {"unreal": fake}); self.module_patch.start()
        spec = importlib.util.spec_from_file_location("holder_author_fixture", SOURCE)
        self.module = importlib.util.module_from_spec(spec); spec.loader.exec_module(self.module)
        self.module.STATUS_PATH = self.directory / "workspace/Saved/thermal-holder-authoring.json"
        self.module.SUCCESS_PATH = self.directory / "workspace/Saved/thermal-holder-success.json"

    def tearDown(self):
        self.module_patch.stop(); self.environment.stop(); self.temp.cleanup()

    def row(self, **changes):
        result = SimpleNamespace(package_name="/ZoneFPVThermal/Thermal/BP_ThermalRetentionHolder",
            asset_name="BP_ThermalRetentionHolder",
            asset_class_path=SimpleNamespace(package_name="/Script/Engine", asset_name="Blueprint"),
            is_valid=lambda: True)
        result.__dict__.update(changes); return result

    def write_ledger(self, assets=None):
        self.ledger.parent.mkdir(parents=True, exist_ok=True)
        self.ledger.write_text(json.dumps({"schema":1,"created_by":"ZoneFPV thermal material authoring",
            "project":str(self.project),"assets":assets if assets is not None else [self.module.ASSET_PATH]}))

    def reject_without_mutation(self):
        with self.assertRaises(Exception): self.module.author()
        self.assertEqual((self.creates,self.adds,self.compiles,self.saves),(0,0,0,0))

    def author_and_receipt(self):
        result = self.module.author(); self.module.save_status(result); return result

    def test_hard_reference_blueprint_has_only_null_bounded_defaults_and_no_runtime_claim(self):
        result = self.module.author()
        self.assertEqual((self.creates,self.adds,self.compiles,self.saves),(1,1,1,1))
        self.assertEqual(result["reference_cap"],2177)
        refs = self.cdo.properties["RetainedMaterials"]
        self.assertIs(refs.element_type,MaterialInterface)
        self.assertEqual(len(refs),2177); self.assertTrue(all(value is None for value in refs))
        self.assertEqual(self.member_options,[False,False,False])
        self.assertTrue(result["cdo_default_readback_verified"])
        for key in ("native_static_array_dimension","ue_blueprint_compile_verified","ue_cook_succeeded",
                    "runtime_holder_created","runtime_gc_retention_verified","game_compatibility_verified"):
            self.assertIs(result[key],False)
        self.assertEqual(result["source_asset_sha256"],self.digest(self.source))
        self.assertEqual(json.loads(self.ledger.read_text())["assets"],[self.module.ASSET_PATH])

    def test_existing_successfully_receipted_holder_is_verified_without_rebuild_or_save(self):
        self.author_and_receipt(); before=self.source.read_bytes()
        result=self.module.author()
        self.assertTrue(result["existing_verified_without_mutation"])
        self.assertEqual((self.creates,self.adds,self.compiles,self.saves,self.loads),(1,1,1,1,1))
        self.assertEqual(self.source.read_bytes(),before)

    def test_transient_failure_status_does_not_poison_unchanged_successful_asset(self):
        self.author_and_receipt()
        success = self.module.SUCCESS_PATH.read_bytes()
        self.values["mounted"] = False
        with self.assertRaises(RuntimeError): self.module.author()
        self.module.save_status({"schema":1,"state":"holder_authoring_failed","error":"fixture transient mount failure"})
        self.assertEqual(self.module.SUCCESS_PATH.read_bytes(),success)
        self.assertEqual(json.loads(self.module.STATUS_PATH.read_text())["state"],"holder_authoring_failed")
        self.values["mounted"] = True
        result = self.module.author()
        self.assertTrue(result["existing_verified_without_mutation"])
        self.assertEqual((self.creates,self.adds,self.compiles,self.saves,self.loads),(1,1,1,1,1))

    def test_new_holder_preserves_both_material_ledger_entries(self):
        owned=["/ZoneFPVThermal/Thermal/M_PP_ThermalComposite","/ZoneFPVThermal/Thermal/M_ThermalEncoder"]
        self.write_ledger(owned); self.module.author()
        self.assertEqual(json.loads(self.ledger.read_text())["assets"],owned+[self.module.ASSET_PATH])

    def test_missing_project_receipt_and_wrong_namespace_fail_before_creation(self):
        for key,value in (("ZONEFPV_THERMAL_PROJECT_PATH",""),("ZONEFPV_THERMAL_OFFICIAL_MOD_RECEIPT",""),
                          ("ZONEFPV_THERMAL_PACKAGE_ROOT","/Game/Other")):
            with self.subTest(key=key),patch.dict(os.environ,{key:value}): self.reject_without_mutation()

    def test_wrong_receipt_hash_or_unmounted_plugin_fail_before_creation(self):
        self.values["mounted"]=False; self.reject_without_mutation()
        self.values["mounted"]=True; self.descriptor.write_text("{}"); self.reject_without_mutation()

    def test_required_api_missing_or_pin_fallback_does_not_create_a_blueprint(self):
        original=self.api.BlueprintEditorLibrary.get_array_type
        del self.api.BlueprintEditorLibrary.get_array_type
        self.reject_without_mutation(); self.api.BlueprintEditorLibrary.get_array_type=original
        for text in ('(PinCategory="int",ContainerType=Array)',
                     '(PinCategory="softobject",PinSubCategoryObject="/Script/Engine.MaterialInterface",ContainerType=Array)',
                     '(PinCategory="object",PinSubCategoryObject="/Script/Engine.Object",ContainerType=Array)',
                     '(PinCategory="object",PinSubCategoryObject="/Script/Engine.MaterialInterfaceOther",ContainerType=Array)',
                     '(PinCategory="object",PinSubCategoryObject="/Script/Engine.MaterialInterface",ContainerType=Array,bIsWeakPointer=True)',
                     '(PinCategory="object",PinSubCategoryObject="/Script/Engine.MaterialInterface",ContainerType=Array,bIsReference=True)',
                     '(PinCategory="object",PinSubCategoryObject="/Script/Engine.MaterialInterface",ContainerType=None)'):
            with self.subTest(pin=text): self.array_pin=text; self.reject_without_mutation()

    def test_object_pin_is_also_checked_before_array_conversion(self):
        for text in ('(PinCategory="int")',
                     '(PinCategory="object",PinSubCategoryObject="/Script/Engine.MaterialInterface",bIsWeakPointer=True)',
                     '(PinCategory="object",PinSubCategoryObject="/Script/Engine.MaterialInterface",bIsReference=True)'):
            with self.subTest(pin=text): self.object_pin=text; self.reject_without_mutation()

    def test_unmanaged_physical_holder_and_registry_only_entry_are_rejected(self):
        self.source.parent.mkdir(parents=True); self.source.write_bytes(b"foreign")
        self.reject_without_mutation(); self.source.unlink()
        self.write_ledger(); self.existing=True; self.reject_without_mutation()

    def test_owned_physical_registry_miss_never_takes_a_create_branch(self):
        self.source.parent.mkdir(parents=True); self.source.write_bytes(b"owned"); self.write_ledger()
        self.scan_registers=False; self.reject_without_mutation()
        self.assertEqual(self.scans,[([self.module.PACKAGE],True)])

    def test_existing_holder_metadata_must_name_the_exact_blueprint(self):
        self.source.parent.mkdir(parents=True); self.source.write_bytes(b"owned"); self.write_ledger()
        wrong=[[],[self.row(),self.row()],[self.row(package_name="/Game/Foreign")],
               [self.row(asset_name="Other")],[self.row(is_valid=lambda:False)],
               [self.row(asset_class_path=SimpleNamespace(package_name="/Script/Engine",asset_name="Material"))]]
        for rows in wrong:
            with self.subTest(rows=rows): self.rows=rows; self.reject_without_mutation()

    def test_existing_owned_source_requires_unchanged_successful_holder_receipt(self):
        self.author_and_receipt(); status=json.loads(self.module.SUCCESS_PATH.read_text())
        for key,value in (("source_asset_sha256","0"*64),("state","holder_authoring_failed"),
                          ("generated_class","/Game/Other.Other_C"),("reference_cap",1)):
            bad=dict(status,**{key:value}); self.module.SUCCESS_PATH.write_text(json.dumps(bad))
            with self.subTest(key=key),self.assertRaisesRegex(RuntimeError,"successful authoring evidence"):
                self.module.author()
        self.assertEqual(self.loads,0)

    def test_add_variable_or_generated_class_failure_prevents_save(self):
        self.add_ok=False
        with self.assertRaisesRegex(RuntimeError,"Could not add"): self.module.author()
        self.add_ok=True; self.compile_ok=False
        with self.assertRaisesRegex(RuntimeError,"generate the expected"): self.module.author()
        self.assertEqual(self.saves,0)

    def test_wrong_generated_class_and_non_null_or_wrong_length_cdo_fail_save(self):
        self.generated.path="/Game/Foreign.Foreign_C"
        with self.assertRaises(RuntimeError): self.module.author()
        self.generated.path=self.module.CLASS_PATH
        for refs in ([None],Array(MaterialInterface)):
            with self.subTest(refs=refs):
                self.bad_refs=refs
                with self.assertRaisesRegex(RuntimeError,"default length"): self.module.author()
        bad=Array(MaterialInterface);bad.resize(2177);bad[2176]=object();self.bad_refs=bad
        with self.assertRaisesRegex(RuntimeError,"only null"): self.module.author()
        self.assertEqual(self.saves,0)

    def test_abstract_or_const_mutation_is_rejected(self):
        for prop in ("generate_abstract_class","generate_const_class"):
            self.compile_hook=lambda prop=prop:self.blueprint.properties.__setitem__(prop,True)
            with self.subTest(prop=prop),self.assertRaisesRegex(RuntimeError,"concrete mutable"):
                self.module.author()
        self.assertEqual(self.saves,0)

    def test_false_save_missing_file_and_empty_file_never_report_authored(self):
        self.save_ok=False
        with self.assertRaisesRegex(RuntimeError,"Could not save"):self.module.author()
        self.save_ok=True;self.write_file=False
        with self.assertRaisesRegex(RuntimeError,"absent, empty"):self.module.author()
        self.write_file=True;self.package_bytes=b""
        with self.assertRaisesRegex(RuntimeError,"absent, empty"):self.module.author()

    def test_nested_source_redirect_and_ledger_race_fail_without_foreign_overwrite(self):
        original=Path.resolve
        def resolve(path,*args,**kwargs):
            return self.directory/"Foreign.uasset" if path==self.source else original(path,*args,**kwargs)
        with patch.object(Path,"resolve",resolve):self.reject_without_mutation()
        self.create_hook=lambda:self.write_ledger(["/Game/Foreign"])
        with self.assertRaisesRegex(RuntimeError,"ledger changed"):self.module.author()
        self.assertEqual(json.loads(self.ledger.read_text())["assets"],["/Game/Foreign"])
        self.assertEqual((self.adds,self.compiles,self.saves),(0,0,0))


if __name__ == "__main__":
    unittest.main()
