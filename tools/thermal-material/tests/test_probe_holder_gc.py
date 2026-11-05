"""Model wrapper roots separately from native reference edges; no SDK GC claim."""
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
SOURCE = DIRECTORY.parent / "probe_holder_gc.py"
SPEC = importlib.util.spec_from_file_location("gc_namespace_fixture", DIRECTORY / "test_mod_namespace.py")
NS = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(NS)


class Array(list):
    pass


class BoundArray(Array):
    """Model a reflected array view without storing material wrappers."""
    def __init__(self, engine, native):
        self.engine, self.native = engine, native
    def __len__(self): return len(self.native.refs)
    def __iter__(self):
        for value in self.native.refs:
            yield self.engine.wrap(value)
    def __getitem__(self, index): return self.engine.wrap(self.native.refs[index])
    def __setitem__(self, index, value):
        if self.engine.ignore_cell_writes: return
        self.native.refs[index] = value.native if value is not None else None
        if value is not None: value.native.ever_held = True
        self.engine.cell_writes += 1
        if self.engine.throw_after_set:
            self.engine.throw_after_set = False
            raise RuntimeError("mock native cell wrote and then threw")


class Native:
    def __init__(self, path, kind, outer=None, root=False):
        self.path, self.kind, self.outer, self.root = path, kind, outer, root
        self.refs, self.parent, self.wrappers, self.alive = [], None, 0, True
        self.ever_held = False


class Object:
    def __init__(self, engine, native):
        self.engine, self.native = engine, native
        native.wrappers += 1
    def __del__(self):
        self.native.wrappers -= 1
    def __eq__(self, other):
        return isinstance(other, Object) and self.native is other.native
    def get_path_name(self): return self.native.path
    def get_name(self): return self.native.path.rsplit(".", 1)[-1]
    def get_class(self): return self.engine.generated
    def get_outer(self): return self.engine.wrap(self.native.outer)
    def get_editor_property(self, name):
        if name == "parent": return self.engine.wrap(self.native.parent)
        assert name == "RetainedMaterials"
        if self.engine.detached_array:
            return Array(self.engine.wrap(value) for value in self.native.refs)
        return BoundArray(self.engine, self.native)
    def set_editor_property(self, name, value):
        self.engine.whole_property_sets += 1
        raise RuntimeError("RetainedMaterials cannot be edited on instances")


class PrimaryDataAsset(Object): pass
class MaterialInterface(Object): pass
class MaterialInstanceDynamic(MaterialInterface): pass


class Engine:
    """Registry is native memory, not a GC root. Python wrappers are roots."""
    def __init__(self, owner):
        self.owner = owner
        self.natives = {}
        self.transient = self.add("/Engine/Transient", "package", root=True)
        self.parent = self.add("/ZoneFPVThermal/Thermal/M_ThermalEncoder.M_ThermalEncoder", "material", root=True)
        self.cdo = self.add("/ZoneFPVThermal/Thermal/Default__BP_ThermalRetentionHolder_C", "holder", root=True)
        self.cdo.refs = [None] * 2177
        self.generated = SimpleNamespace(get_path_name=lambda: owner.module.HOLDER_CLASS)
        self.requests = self.ticks = self.creates = self.mid_creates = self.scans = 0
        self.queued = False
        self.collections = []
        self.control_leak = self.released_leak = self.ignore_edges = self.wrong_outer = False
        self.throw_after_set = False
        self.detached_array = self.ignore_cell_writes = False
        self.cell_writes = self.whole_property_sets = 0
        self.flags = []
        self.transient_flag = object()
        self.holder = None
        self.scheduler = []

    def add(self, path, kind, outer=None, root=False):
        value = Native(path, kind, outer, root)
        self.natives[path] = value
        return value

    def wrap(self, native):
        if native is None or not native.alive: return None
        cls = {"holder": PrimaryDataAsset, "mid": MaterialInstanceDynamic,
               "material": MaterialInterface}.get(native.kind, Object)
        return cls(self, native)

    def find(self, outer, name, type, follow_redirectors):
        assert follow_redirectors is False
        assert type is Object
        path = (outer.native.path + "." + name) if outer is not None else name
        return self.wrap(self.natives.get(path))

    def new(self, cls, outer, name):
        assert cls is self.generated
        self.creates += 1
        self.holder = self.add(outer.native.path + "." + name, "holder", outer.native)
        self.holder.refs = list(self.cdo.refs)
        return self.wrap(self.holder)

    def mid(self, world, parent, name, creation_flags):
        assert world is None
        assert parent.native is self.parent
        assert creation_flags is self.transient_flag
        self.mid_creates += 1; self.flags.append(creation_flags)
        outer = self.parent if self.wrong_outer else self.transient
        value = self.add(outer.path + "." + name, "mid", outer)
        value.parent = self.parent
        return self.wrap(value)

    def request(self):
        self.requests += 1; self.queued = True

    def tick(self):
        self.ticks += 1
        if not self.queued: return
        self.queued = False
        self.collections.append({value.path:value.wrappers for value in self.natives.values()
                                 if value.alive and value.kind == "mid"})
        held = {id(item) for value in self.natives.values() if value.alive for item in value.refs if item is not None}
        roots = [value for value in self.natives.values() if value.alive and
                 (value.root or value.wrappers > 0 or
                  self.control_leak and value.path.endswith("_3") or
                  self.released_leak and value.kind == "mid" and value.ever_held and id(value) not in held)]
        seen = set()
        while roots:
            value = roots.pop()
            if id(value) in seen: continue
            seen.add(id(value))
            if value.outer is not None: roots.append(value.outer)
            if value.parent is not None: roots.append(value.parent)
            if not self.ignore_edges: roots.extend(item for item in value.refs if item is not None)
        for value in self.natives.values():
            if id(value) not in seen: value.alive = False

    def bind(self, api):
        api.Object = Object; api.PrimaryDataAsset = PrimaryDataAsset
        api.MaterialInterface = MaterialInterface; api.MaterialInstanceDynamic = MaterialInstanceDynamic
        api.Array = Array
        api.SystemLibrary = SimpleNamespace(get_engine_version=lambda:"5.5.4-mocked", collect_garbage=self.request)
        api.MaterialLibrary = SimpleNamespace(create_dynamic_material_instance=self.mid)
        api.MIDCreationFlags = SimpleNamespace(TRANSIENT=self.transient_flag)
        api.find_object = self.find
        api.find_package = lambda path:self.wrap(self.natives.get(path))
        api.new_object = self.new
        api.load_class = lambda outer,path,type:self.generated if path==self.owner.module.HOLDER_CLASS else None
        api.load_asset = lambda path,type,follow_redirectors:self.wrap(self.parent)
        api.get_default_object = lambda cls:self.wrap(self.cdo)
        def scan(paths, force_rescan):
            assert paths == [self.owner.module.PACKAGE] and force_rescan is True
            self.scans += 1
        api.AssetRegistryHelpers = SimpleNamespace(get_asset_registry=lambda:SimpleNamespace(scan_paths_synchronous=scan))
        api.AutomationScheduler = SimpleNamespace(add_latent_command=self.scheduler.append)


class ProbeTests(unittest.TestCase):
    digest = staticmethod(NS.NamespaceTests.digest)
    write_receipt = NS.NamespaceTests.write_receipt
    convert = NS.NamespaceTests.convert

    def setUp(self):
        NS.NamespaceTests.setUp(self)
        self.tools = self.directory / "tools"; self.tools.mkdir()
        for name in ("mod_namespace.py", "author_holder.py", "author_encoder.py"):
            (self.tools/name).write_bytes((DIRECTORY.parent/name).read_bytes())
        self.saved = self.tools / "Saved"; self.saved.mkdir()
        self.holder_source = self.content / "Thermal/BP_ThermalRetentionHolder.uasset"
        self.parent_source = self.content / "Thermal/M_ThermalEncoder.uasset"
        self.holder_source.parent.mkdir()
        self.holder_source.write_bytes(b"mock holder package")
        self.parent_source.write_bytes(b"mock parent package")
        self.module_patch = patch.dict(sys.modules,{"unreal":self.api});self.module_patch.start()
        spec = importlib.util.spec_from_file_location("holder_gc_probe_fixture",SOURCE)
        self.module = importlib.util.module_from_spec(spec);spec.loader.exec_module(self.module)
        self.module.ROOT = self.tools
        self.module.STATUS_PATH = self.saved / "thermal-holder-gc-probe.json"
        self.engine = Engine(self);self.engine.bind(self.api)
        namespace=NS.MODULE.validate_owned_mod(self.api,str(self.receipt_path),str(self.project))
        common={"schema":1,"project":str(self.project),"official_mod_namespace":namespace,
                "namespace_helper_sha256":self.digest(self.tools/"mod_namespace.py")}
        holder=dict(common,state="editor_holder_asset_authored",asset=self.module.HOLDER_ASSET+"."+self.module.HOLDER,
            source_asset=str(self.holder_source),source_asset_sha256=self.digest(self.holder_source),
            author_script_sha256=self.digest(self.tools/"author_holder.py"),generated_class=self.module.HOLDER_CLASS,
            variable="RetainedMaterials",reference_cap=2177,cdo_default_readback_verified=True)
        parent=dict(common,state="editor_encoder_asset_authored",material=self.module.PARENT_ASSET+"."+self.module.PARENT,
            source_material=str(self.parent_source),source_material_sha256=self.digest(self.parent_source),
            author_script_sha256=self.digest(self.tools/"author_encoder.py"))
        (self.saved/"thermal-holder-success.json").write_text(json.dumps(holder))
        (self.saved/"thermal-encoder-authoring.json").write_text(json.dumps(parent))
        ledger=self.project.parent/"Saved/ZoneFPVThermal/asset-ownership.json";ledger.parent.mkdir(parents=True)
        ledger.write_text(json.dumps({"schema":1,"created_by":"ZoneFPV thermal material authoring",
            "project":str(self.project),"assets":[self.module.HOLDER_ASSET,self.module.PARENT_ASSET]}))
        self.environment=patch.dict(os.environ,{"ZONEFPV_THERMAL_PROJECT_PATH":str(self.project),
            "ZONEFPV_THERMAL_OFFICIAL_MOD_RECEIPT":str(self.receipt_path)})
        self.environment.start()

    def tearDown(self):
        if self.module._ACTIVE is not None:self.module._ACTIVE.close()
        self.environment.stop();self.module_patch.stop();self.temp.cleanup()

    def run_probe(self,tick=True,hook=None):
        generator=self.module.probe_steps()
        for step in range(100):
            try: self.assertIsNone(next(generator))
            except StopIteration: break
            if tick:self.engine.tick()
            if hook:hook(step)
        else:self.fail("unbounded GC probe")
        return json.loads(self.module.STATUS_PATH.read_text())

    def test_positive_negative_selective_release_and_no_mid_wrappers_at_gc(self):
        before={p:self.digest(p) for p in (self.holder_source,self.parent_source)}
        result=self.run_probe()
        self.assertEqual(result["state"],"sdk_gc_probe_passed_editor_reference_controls")
        self.assertEqual([row["findable"] for row in result["history"]],
            [[True,True,True,False],[False,True,True,False],[False,False,True,False],[False,False,False,False]])
        self.assertEqual((self.engine.creates,self.engine.mid_creates,self.engine.requests,self.engine.ticks),(1,4,4,8))
        self.assertTrue(all(count==0 for row in self.engine.collections for count in row.values()))
        self.assertTrue(result["sdk_holder_reference_controls_verified"])
        self.assertFalse(result["runtime_gc_retention_verified"])
        self.assertFalse(result["native_root_unroot_tested"])
        self.assertEqual(before,{p:self.digest(p) for p in before})
        self.assertTrue(all(value is None for value in self.engine.holder.refs))
        self.assertTrue(all(value is None for value in self.engine.cdo.refs))
        self.assertEqual(self.engine.whole_property_sets, 0)
        self.assertEqual(self.engine.cell_writes, 9)

    def test_scheduling_without_ticks_stays_pending_and_creates_nothing(self):
        status=self.module.schedule_probe()
        self.assertEqual(status["state"],"sdk_gc_probe_pending_editor_ticks")
        self.assertFalse(status["sdk_holder_reference_controls_verified"])
        self.assertNotIn("holder_python_wrapper_kept_alive",status)
        self.assertEqual((len(self.engine.scheduler),self.engine.creates,self.engine.mid_creates),(1,0,0))

    def test_advancing_python_generator_without_engine_frames_is_inconclusive(self):
        result=self.run_probe(tick=False)
        self.assertEqual(result["state"],"sdk_gc_probe_inconclusive")
        self.assertFalse(result["sdk_holder_reference_controls_verified"])
        self.assertEqual((self.engine.requests,len(self.engine.collections)),(3,0))

    def test_hidden_negative_control_root_is_inconclusive_not_pass(self):
        self.engine.control_leak=True;result=self.run_probe()
        self.assertEqual(result["state"],"sdk_gc_probe_inconclusive")
        self.assertEqual(self.engine.requests,3)

    def test_broken_native_holder_reference_traversal_fails_positive_control(self):
        self.engine.ignore_edges=True;result=self.run_probe()
        self.assertEqual(result["state"],"sdk_gc_probe_failed")
        self.assertFalse(result["sdk_holder_reference_controls_verified"])

    def test_hidden_root_after_release_is_inconclusive(self):
        self.engine.released_leak=True;result=self.run_probe()
        self.assertEqual(result["state"],"sdk_gc_probe_inconclusive")
        self.assertEqual(self.engine.requests,4)

    def test_external_cell_tamper_fails_and_cleanup_never_overwrites_it(self):
        foreign=self.engine.add("/Engine/Transient.Foreign","material",root=True)
        def hook(step):
            if step==1:self.engine.holder.refs[1]=foreign
        result=self.run_probe(hook=hook)
        self.assertEqual(result["state"],"sdk_gc_probe_failed")
        self.assertEqual(result["cleanup"],"incomplete_no_foreign_cell_overwrite")
        self.assertIs(self.engine.holder.refs[1],foreign)

    def test_source_change_during_tick_is_failure(self):
        def hook(step):
            if step==0:self.holder_source.write_bytes(b"changed during mock ticks")
        result=self.run_probe(hook=hook)
        self.assertEqual(result["state"],"sdk_gc_probe_failed")
        self.assertIn("changed during experiment",result["error"])

    def test_wrong_mid_outer_is_rejected(self):
        self.engine.wrong_outer=True;result=self.run_probe()
        self.assertEqual(result["state"],"sdk_gc_probe_failed")
        self.assertEqual(self.engine.requests,0)
        self.assertTrue(result["holder_instance_verified"])
        self.assertEqual(result["cleanup"],"owned_transient_holder_cells_cleared")
        self.assertEqual((self.engine.creates,self.engine.mid_creates),(1,1))

    def test_population_cell_write_then_throw_clears_only_verified_owned_cells(self):
        self.engine.throw_after_set=True;result=self.run_probe()
        self.assertEqual(result["state"],"sdk_gc_probe_failed")
        self.assertTrue(result["holder_instance_verified"])
        self.assertEqual(result["cleanup"],"owned_transient_holder_cells_cleared")
        self.assertEqual((self.engine.creates,self.engine.mid_creates,self.engine.requests),(1,1,0))
        self.assertTrue(all(value is None for value in self.engine.holder.refs))

    def test_detached_array_copy_is_rejected_by_fresh_native_readback(self):
        self.engine.detached_array=True;result=self.run_probe()
        self.assertEqual(result["state"],"sdk_gc_probe_failed")
        self.assertFalse(result["sdk_holder_reference_controls_verified"])
        self.assertEqual(self.engine.requests,0)
        self.assertEqual(self.engine.whole_property_sets,0)
        self.assertEqual(result["cleanup"],"owned_transient_holder_cells_cleared")

    def test_ignored_cell_write_is_not_mistaken_for_retention(self):
        self.engine.ignore_cell_writes=True;result=self.run_probe()
        self.assertEqual(result["state"],"sdk_gc_probe_failed")
        self.assertFalse(result["sdk_holder_reference_controls_verified"])
        self.assertEqual(self.engine.requests,0)

    def test_release_cell_write_failure_cannot_report_pass(self):
        def hook(step):
            if step==1:self.engine.ignore_cell_writes=True
        result=self.run_probe(hook=hook)
        self.assertEqual(result["state"],"sdk_gc_probe_failed")
        self.assertFalse(result["sdk_holder_reference_controls_verified"])
        self.assertIn("unexpected non-null",result["error"])
        self.assertEqual(result["cleanup"],"incomplete_no_foreign_cell_overwrite")

    def test_missing_named_transient_flag_rejects_before_object_creation(self):
        del self.api.MIDCreationFlags.TRANSIENT
        result=self.run_probe()
        self.assertEqual(result["state"],"sdk_gc_probe_failed")
        self.assertEqual(self.engine.creates,0)
        self.assertFalse(result["holder_python_wrapper_retention_used"])

    def test_receipt_or_source_hash_mismatch_rejects_before_native_creation(self):
        self.parent_source.write_bytes(b"foreign replacement")
        result=self.run_probe()
        self.assertEqual(result["state"],"sdk_gc_probe_failed")
        self.assertEqual((self.engine.scans,self.engine.creates,self.engine.mid_creates),(0,0,0))

    def test_missing_official_mount_rejects_before_native_creation(self):
        self.values["mounted"]=False
        result=self.run_probe()
        self.assertEqual(result["state"],"sdk_gc_probe_failed")
        self.assertEqual(self.engine.creates,0)

    def test_non_null_or_wrong_size_cdo_cannot_create_instance(self):
        for refs in ([None],[None]*2176+[self.engine.parent]):
            with self.subTest(length=len(refs)):
                self.engine.cdo.refs=refs;result=self.run_probe()
                self.assertEqual(result["state"],"sdk_gc_probe_failed")
                self.assertEqual(self.engine.creates,0)

    def test_generated_class_path_mismatch_is_rejected(self):
        self.engine.generated.get_path_name=lambda:"/Game/Foreign.Foreign_C"
        result=self.run_probe()
        self.assertEqual(result["state"],"sdk_gc_probe_failed")
        self.assertEqual(self.engine.creates,0)

    def test_missing_scheduler_is_inconclusive_without_creation(self):
        del self.api.AutomationScheduler
        result=self.module.schedule_probe()
        self.assertEqual(result["state"],"sdk_gc_probe_inconclusive")
        self.assertEqual(self.engine.creates,0)

    def test_second_schedule_is_rejected_to_bound_process_objects(self):
        self.module.schedule_probe()
        with self.assertRaisesRegex(RuntimeError,"already scheduled"):self.module.schedule_probe()
        self.assertEqual(len(self.engine.scheduler),1)


if __name__=="__main__":unittest.main()
