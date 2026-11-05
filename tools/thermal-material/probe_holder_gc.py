"""SDK-only, tick-staged holder retention experiment; never a runtime GC proof.

Requires a live editor/automation host that pumps AutomationScheduler ticks.
Both command-line Python modes may exit before scheduled work: a pending
receipt or process exit 0 is NOT a successful experiment. No root bits change.
"""
from pathlib import Path
import gc
import hashlib
import importlib.util
import json
import os
import traceback
import uuid

import unreal


ROOT = Path(__file__).resolve().parent
PACKAGE = "/ZoneFPVThermal/Thermal"
HOLDER = "BP_ThermalRetentionHolder"
HOLDER_ASSET = f"{PACKAGE}/{HOLDER}"
HOLDER_CLASS = f"{HOLDER_ASSET}.{HOLDER}_C"
PARENT = "M_ThermalEncoder"
PARENT_ASSET = f"{PACKAGE}/{PARENT}"
VARIABLE = "RetainedMaterials"
CAP = 2177
CELLS = (0, 2047, 2176)  # SDK Python arrays are zero-based, unlike UE4SS Lua.
GC_ATTEMPTS = 3
TICKS_PER_GC = 2
STATUS_PATH = ROOT / "Saved/thermal-holder-gc-probe.json"
_ACTIVE = None


def digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def _pairs(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise RuntimeError("Duplicate GC probe evidence key")
        result[key] = value
    return result


def _read(path):
    if path.resolve() != path or not path.is_file():
        raise RuntimeError("Missing or redirected GC probe evidence")
    with path.open("rb") as stream:
        data = stream.read(262145)
    if len(data) > 262144:
        raise RuntimeError("Oversized GC probe evidence")
    result = json.loads(data.decode("utf-8-sig"), object_pairs_hook=_pairs)
    if not isinstance(result, dict):
        raise RuntimeError("Invalid GC probe evidence")
    return result


def _validate():
    expected = os.environ.get("ZONEFPV_THERMAL_PROJECT_PATH")
    receipt = os.environ.get("ZONEFPV_THERMAL_OFFICIAL_MOD_RECEIPT")
    if not expected or not receipt:
        raise RuntimeError("Explicit project and official mod receipt are required")
    project = Path(unreal.Paths.get_project_file_path()).resolve()
    if project != Path(expected).resolve() or Path(unreal.Paths.project_dir()).resolve() != project.parent:
        raise RuntimeError("Unexpected GC probe project")
    if not unreal.SystemLibrary.get_engine_version().startswith("5.5."):
        raise RuntimeError("GC probe requires UE5.5")
    for owner, method in ((unreal, "load_class"), (unreal, "new_object"), (unreal, "find_object"),
                          (unreal, "find_package"), (unreal, "load_asset"),
                          (unreal.SystemLibrary, "collect_garbage"),
                          (unreal.MaterialLibrary, "create_dynamic_material_instance")):
        if not callable(getattr(owner, method, None)):
            raise RuntimeError(f"Required documented GC probe API unavailable: {method}")
    if getattr(getattr(unreal, "MIDCreationFlags", None), "TRANSIENT", None) is None:
        raise RuntimeError("Documented MIDCreationFlags.TRANSIENT unavailable")
    helper_path = ROOT / "mod_namespace.py"
    helper_hash = digest(helper_path)
    spec = importlib.util.spec_from_file_location("zonefpv_gc_probe_mod_namespace", helper_path)
    helper = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(helper)
    namespace = helper.validate_owned_mod(unreal, receipt, str(project))
    evidence = {str(helper_path): helper_hash, str(Path(__file__).resolve()): digest(__file__)}
    for name, state, asset_field, asset, source_field, sha_field, author in (
        ("thermal-holder-success.json", "editor_holder_asset_authored", "asset",
         f"{HOLDER_ASSET}.{HOLDER}", "source_asset", "source_asset_sha256", "author_holder.py"),
        ("thermal-encoder-authoring.json", "editor_encoder_asset_authored", "material",
         f"{PARENT_ASSET}.{PARENT}", "source_material", "source_material_sha256", "author_encoder.py"),
    ):
        path = ROOT / "Saved" / name
        row = _read(path)
        source = Path(namespace["content_dir"]) / "Thermal" / (HOLDER + ".uasset" if author == "author_holder.py" else PARENT + ".uasset")
        if (type(row.get("schema")) is not int or row["schema"] != 1 or row.get("state") != state
                or row.get("project") != str(project) or row.get(asset_field) != asset
                or row.get("official_mod_namespace") != namespace
                or row.get("namespace_helper_sha256") != helper_hash
                or row.get("author_script_sha256") != digest(ROOT / author)
                or row.get(source_field) != str(source)
                or source.resolve() != source or not source.is_file()
                or source.stat().st_size == 0 or row.get(sha_field) != digest(source)):
            raise RuntimeError("GC probe source/authoring receipt mismatch")
        if author == "author_holder.py" and (row.get("generated_class") != HOLDER_CLASS
                or row.get("variable") != VARIABLE or row.get("reference_cap") != CAP
                or row.get("cdo_default_readback_verified") is not True):
            raise RuntimeError("GC probe holder class receipt mismatch")
        evidence[str(path)] = digest(path)
        evidence[str(source)] = digest(source)
        evidence[str(ROOT / author)] = digest(ROOT / author)
    ledger = _read(project.parent / "Saved/ZoneFPVThermal/asset-ownership.json")
    if (type(ledger.get("schema")) is not int or ledger["schema"] != 1
            or ledger.get("created_by") != "ZoneFPV thermal material authoring"
            or ledger.get("project") != str(project) or not isinstance(ledger.get("assets"), list)
            or len(ledger["assets"]) > 256 or any(not isinstance(v, str) for v in ledger["assets"])
            or len(set(ledger["assets"])) != len(ledger["assets"])
            or not {HOLDER_ASSET, PARENT_ASSET}.issubset(ledger["assets"])):
        raise RuntimeError("GC probe requires both exact owned assets in the ledger")
    if digest(helper_path) != helper_hash:
        raise RuntimeError("GC probe namespace helper changed")
    return {"project": str(project), "official_mod_namespace": namespace, "evidence_sha256": evidence}


def _unchanged(context):
    if any(digest(path) != expected for path, expected in context["evidence_sha256"].items()):
        raise RuntimeError("GC probe source/evidence changed during experiment")


def _refs(holder):
    refs = holder.get_editor_property(VARIABLE)
    if not isinstance(refs, unreal.Array) or len(refs) != CAP:
        raise RuntimeError("GC probe holder array has wrong type or length")
    return refs


def _all_null(holder):
    # This helper frame, array and any element wrappers die before GC requests.
    if any(value is not None for value in _refs(holder)):
        raise RuntimeError("GC probe expected only null holder cells")


def _create_holder(token):
    unreal.AssetRegistryHelpers.get_asset_registry().scan_paths_synchronous([PACKAGE], force_rescan=True)
    cls = unreal.load_class(None, HOLDER_CLASS, unreal.PrimaryDataAsset)
    if cls is None or cls.get_path_name() != HOLDER_CLASS:
        raise RuntimeError("GC probe could not load the exact holder generated class")
    _all_null(unreal.get_default_object(cls))
    outer = unreal.find_package("/Engine/Transient")
    if outer is None or outer.get_path_name() != "/Engine/Transient":
        raise RuntimeError("Verified transient package unavailable")
    name = "ZoneFPV_GC_Holder_" + token
    if unreal.find_object(outer, name, unreal.Object, follow_redirectors=False) is not None:
        raise RuntimeError("GC probe unique holder name already exists")
    holder = unreal.new_object(cls, outer=outer, name=name)
    if (not isinstance(holder, unreal.PrimaryDataAsset) or holder.get_class() != cls
            or holder.get_name() != name or holder.get_outer() != outer
            or holder.get_path_name() != "/Engine/Transient." + name):
        raise RuntimeError("GC probe holder construction readback failed")
    _all_null(holder)
    return holder


def _populate(holder, token):
    parent = unreal.load_asset(PARENT_ASSET, unreal.MaterialInterface, follow_redirectors=False)
    if not isinstance(parent, unreal.MaterialInterface) or parent.get_path_name() != f"{PARENT_ASSET}.{PARENT}":
        raise RuntimeError("GC probe exact owned parent material unavailable")
    refs = _refs(holder)
    paths = []
    for index in range(4):
        name = f"ZoneFPV_GC_MID_{token}_{index}"
        full_path = "/Engine/Transient." + name
        if unreal.find_object(None, full_path, unreal.Object, follow_redirectors=False) is not None:
            raise RuntimeError("GC probe unique MID name already exists")
        mid = unreal.MaterialLibrary.create_dynamic_material_instance(
            None, parent, name, unreal.MIDCreationFlags.TRANSIENT)
        if (not isinstance(mid, unreal.MaterialInstanceDynamic) or mid.get_name() != name
                or mid.get_path_name() != full_path or mid.get_outer() != holder.get_outer()
                or mid.get_editor_property("parent") != parent):
            raise RuntimeError("GC probe transient MID creation readback failed")
        paths.append(full_path)
        if index < len(CELLS):
            refs[CELLS[index]] = mid
    # Mutate the reflected array view, never assign the whole instance property.
    # The authored variable is DisableEditOnInstance. A fresh read below must
    # prove the view wrote native cells; a detached/copy-only view fails closed.
    _check_cells(holder, paths, released=0)
    return paths  # Strings only; no MID, array, list-of-wrappers or frame escapes.


def _check_cells(holder, paths, released):
    refs = _refs(holder)
    expected = dict(zip(CELLS[released:], paths[released:3]))
    for index, value in enumerate(refs):
        wanted = expected.get(index)
        if wanted is None:
            if value is not None:
                raise RuntimeError("GC probe unexpected non-null holder cell")
        elif not isinstance(value, unreal.MaterialInstanceDynamic) or value.get_path_name() != wanted:
            raise RuntimeError("GC probe exact retained MID cell changed")


def _release(holder, paths, released):
    _check_cells(holder, paths, released)
    refs = _refs(holder)
    refs[CELLS[released]] = None
    _check_cells(holder, paths, released + 1)


def _clear_partial(holder, paths):
    # A setter may write and then throw, or population may stop before all
    # cells are filled. Validate every non-null cell before clearing any.
    refs = _refs(holder)
    expected = dict(zip(CELLS, paths[:3]))
    for index, value in enumerate(refs):
        if value is not None and (index not in expected
                or not isinstance(value, unreal.MaterialInstanceDynamic)
                or value.get_path_name() != expected[index]):
            raise RuntimeError("GC probe cannot clear a foreign partial-population cell")
    for index in CELLS:
        refs[index] = None
    _all_null(holder)


def _observe(paths):
    observations = []
    for path in paths:
        value = unreal.find_object(None, path, unreal.Object, follow_redirectors=False)
        if value is not None and (not isinstance(value, unreal.MaterialInstanceDynamic) or value.get_path_name() != path):
            raise RuntimeError("GC probe lookup returned a foreign object")
        observations.append(value is not None)
    return observations  # Only bools leave this frame. No wrapper crosses GC.


def save_status(status):
    STATUS_PATH.parent.mkdir(parents=True, exist_ok=True)
    STATUS_PATH.write_text(json.dumps(status, indent=2) + "\n", encoding="utf-8")


def _status(state, **details):
    return dict({"schema": 1, "state": state, "probe_script_sha256": digest(__file__),
        "sdk_only": True, "native_root_unroot_tested": False, "runtime_gc_retention_verified": False,
        "sdk_holder_reference_controls_verified": False,
        "game_compatibility_verified": False,
        "holder_retention_boundary": "SDK holder intentionally held by Python wrapper during controls; native root/unroot untested",
        "ue_gc_semantics": "SystemLibrary.collect_garbage queued; AutomationScheduler editor ticks required",
        "observation_semantics": "find_object absence after requested GC; no physical allocator/free proof",
        "gc_attempts_per_phase_cap": GC_ATTEMPTS, "editor_ticks_per_gc_request": TICKS_PER_GC}, **details)


def _collection():
    gc.collect()
    unreal.SystemLibrary.collect_garbage()
    for _ in range(TICKS_PER_GC):
        yield None
    gc.collect()


def probe_steps():
    """Schedule this generator in a ticking SDK host. All yields carry None."""
    holder = None
    context = None
    paths = None
    released = 0
    history = []
    terminal = None
    token = uuid.uuid4().hex
    construction_attempted = False
    holder_verified = False
    try:
        context = _validate()
        construction_attempted = True
        holder = _create_holder(token)
        holder_verified = True
        paths = [f"/Engine/Transient.ZoneFPV_GC_MID_{token}_{index}" for index in range(4)]
        _populate(holder, token)
        save_status(_status("sdk_gc_probe_pending_editor_ticks", context=context,
                            token=token, phase="negative_control", paths=paths))
        for phase in range(4):
            complete = False
            for attempt in range(1, GC_ATTEMPTS + 1):
                yield from _collection()
                _unchanged(context)
                observed = _observe(paths)
                _check_cells(holder, paths, released)
                history.append({"released_cells": released, "attempt": attempt, "findable": observed})
                if not all(observed[index] for index in range(released, 3)):
                    raise RuntimeError("Retained positive-control MID disappeared")
                if any(observed[index] for index in range(released)) or observed[3]:
                    continue
                complete = True
                break
            if not complete:
                terminal = _status("sdk_gc_probe_inconclusive", context=context, token=token, paths=paths,
                    history=history, reason="Unretained or released control remains findable; GC completion or hidden retention not proven")
                break
            if phase < 3:
                _release(holder, paths, released)
                released += 1
                save_status(_status("sdk_gc_probe_pending_editor_ticks", context=context, token=token,
                    paths=paths, history=history, phase=f"release_{released}"))
        if terminal is None:
            _all_null(holder)
            _all_null(unreal.get_default_object(holder.get_class()))
            _unchanged(context)
            terminal = _status("sdk_gc_probe_passed_editor_reference_controls", context=context,
                token=token, paths=paths, history=history, sdk_holder_reference_controls_verified=True,
                unretained_control_collected=True, all_released_mids_no_longer_findable=True,
                cdo_unchanged_null=True, source_files_unchanged=True,
                boundary="Python wrapper intentionally retains SDK holder; native root/unroot and cooked game holder remain untested")
    except Exception:
        terminal = _status("sdk_gc_probe_failed", context=context, token=token,
                           history=history, error=traceback.format_exc())
    finally:
        # Never save assets or use borrowed original materials. Only our newly
        # constructed transient holder is cleared; changed cells fail closed.
        cleanup = "construction_failed_holder_cleanup_unverified" if construction_attempted else "no_holder_construction_attempted"
        if holder is not None and paths is not None:
            try:
                _clear_partial(holder, paths)
                cleanup = "owned_transient_holder_cells_cleared"
            except Exception:
                cleanup = "incomplete_no_foreign_cell_overwrite"
                if terminal is not None:
                    terminal["cleanup_error"] = traceback.format_exc()
                    terminal["state"] = "sdk_gc_probe_failed"
                    terminal["sdk_holder_reference_controls_verified"] = False
        holder = None
        if terminal is not None:
            terminal["holder_construction_attempted"] = construction_attempted
            terminal["holder_instance_verified"] = holder_verified
            terminal["holder_python_wrapper_retention_used"] = holder_verified
            terminal["cleanup"] = cleanup
            save_status(terminal)


def schedule_probe():
    """Return scheduling status, never a synchronous PASS. Exit0 is no proof."""
    global _ACTIVE
    if _ACTIVE is not None:
        raise RuntimeError("This module already scheduled one bounded GC probe")
    scheduler = getattr(unreal, "AutomationScheduler", None)
    if not callable(getattr(scheduler, "add_latent_command", None)):
        status = _status("sdk_gc_probe_inconclusive", reason="Documented AutomationScheduler unavailable; no objects created")
        save_status(status)
        return status
    _ACTIVE = probe_steps()
    status = _status("sdk_gc_probe_pending_editor_ticks", reason="Scheduled only; final control receipt required, process exit0 does not prove GC")
    save_status(status)
    scheduler.add_latent_command(_ACTIVE)
    return status


if __name__ == "__main__":
    schedule_probe()
