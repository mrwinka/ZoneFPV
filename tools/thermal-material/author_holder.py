"""Source-only author for a future private thermal reference-holder class.

No runtime object is instantiated or rooted here. Blueprint supplies a dynamic
hard-object-reference TArray with pre-sized null defaults, not static ArrayDim.
Actual cooker, native owner/root provider and forced-GC tests remain required.
"""
from pathlib import Path
import hashlib
import importlib.util
import json
import os
import re
import traceback

import unreal


ROOT = Path(__file__).resolve().parent
PACKAGE = "/ZoneFPVThermal/Thermal"
ASSET_NAME = "BP_ThermalRetentionHolder"
ASSET_PATH = f"{PACKAGE}/{ASSET_NAME}"
CLASS_PATH = f"{ASSET_PATH}.{ASSET_NAME}_C"
VARIABLE = "RetainedMaterials"
ORIGINAL_REFERENCE_CAP = 2048
TIER_REFERENCE_CAP = 128
COMPOSITOR_REFERENCE_CAP = 1
REFERENCE_CAP = ORIGINAL_REFERENCE_CAP + TIER_REFERENCE_CAP + COMPOSITOR_REFERENCE_CAP
STATUS_PATH = ROOT / "Saved" / "thermal-holder-authoring.json"
SUCCESS_PATH = ROOT / "Saved" / "thermal-holder-success.json"
LEDGER_CREATOR = "ZoneFPV thermal material authoring"


def digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def save_status(status):
    STATUS_PATH.parent.mkdir(parents=True, exist_ok=True)
    STATUS_PATH.write_text(json.dumps(status, indent=2) + "\n", encoding="utf-8")
    # A transient attempt failure must not erase the source-bound evidence
    # required to verify an unchanged existing asset on the next attempt.
    if status.get("state") == "editor_holder_asset_authored":
        SUCCESS_PATH.parent.mkdir(parents=True, exist_ok=True)
        SUCCESS_PATH.write_text(json.dumps(status, indent=2) + "\n", encoding="utf-8")


def _pairs(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise RuntimeError("Duplicate authoring evidence key")
        result[key] = value
    return result


def _json(path):
    if path.resolve() != path or not path.is_file():
        raise RuntimeError("Missing or redirected holder authoring evidence")
    with path.open("rb") as stream:
        data = stream.read(262145)
    if len(data) > 262144:
        raise RuntimeError("Oversized holder authoring evidence")
    value = json.loads(data.decode("utf-8-sig"), object_pairs_hook=_pairs)
    if not isinstance(value, dict):
        raise RuntimeError("Invalid holder authoring evidence")
    return value, data


def _ledger(project):
    path = project.parent / "Saved/ZoneFPVThermal/asset-ownership.json"
    if path.resolve() != path:
        raise RuntimeError("Redirected generated-asset ownership ledger")
    ledger = {"schema": 1, "created_by": LEDGER_CREATOR,
              "project": str(project), "assets": []}
    snapshot = None
    if path.exists():
        ledger, snapshot = _json(path)
        if (type(ledger.get("schema")) is not int or ledger["schema"] != 1
                or ledger.get("created_by") != LEDGER_CREATOR
                or not isinstance(ledger.get("project"), str)
                or Path(ledger["project"]).resolve() != project
                or not isinstance(ledger.get("assets"), list)
                or len(ledger["assets"]) > 256
                or any(not isinstance(item, str) for item in ledger["assets"])
                or len(set(ledger["assets"])) != len(ledger["assets"])):
            raise RuntimeError("Invalid generated-asset ownership ledger")
    return path, ledger, snapshot


def _discover_blueprint(assets, source, owned):
    """The frozen common discovery helper is Material-only, so cannot be used.

    This guard queries Blueprint metadata without loading AssetData or allowing
    an existing physical file to take a create branch after a registry miss.
    """
    physical = source.exists()
    registry = None
    if physical:
        if not source.is_file() or not owned:
            raise RuntimeError("Existing unmanaged holder package")
        registry = unreal.AssetRegistryHelpers.get_asset_registry()
        registry.scan_paths_synchronous([PACKAGE], force_rescan=True)
    exists = assets.does_asset_exist(ASSET_PATH)
    if type(exists) is not bool:
        raise RuntimeError("Invalid holder registry existence result")
    if exists and not owned:
        raise RuntimeError("Existing unmanaged holder asset")
    if physical != exists:
        raise RuntimeError("Holder physical/registry discovery mismatch; refusing create or load")
    if physical:
        rows = registry.get_assets_by_package_name(unreal.Name(ASSET_PATH), include_only_on_disk_assets=True)
        if rows is None or len(rows) != 1:
            raise RuntimeError("Expected one exact on-disk holder Blueprint")
        row = rows[0]
        klass = row.asset_class_path
        if (row.is_valid() is not True or str(row.package_name) != ASSET_PATH
                or str(row.asset_name) != ASSET_NAME
                or str(klass.package_name) != "/Script/Engine" or str(klass.asset_name) != "Blueprint"):
            raise RuntimeError("Holder metadata is not the exact Blueprint package")
        if source.resolve() != source or not source.is_file():
            raise RuntimeError("Holder source changed during discovery")
    return exists


def _pin_contract(pin, array):
    # EdGraphPinType is opaque in the Python reference, but StructBase's
    # documented export_text provides a real semantic readback. Never accept
    # BlueprintEditorLibrary's documented fallback-to-int result silently.
    text = pin.export_text()
    category = re.search(r'\bPinCategory\s*=\s*"?([A-Za-z]+)', text)
    container = re.search(r'\bContainerType\s*=\s*(?:EPinContainerType::)?"?([A-Za-z]+)', text)
    material = re.search(r'/Script/Engine\.MaterialInterface(?=[\s\x27"(),]|$)', text)
    if not category or category.group(1) != "object" or not material:
        raise RuntimeError("Holder variable type is not a hard MaterialInterface object reference")
    for name in ("bIsWeakPointer", "bIsReference"):
        flag = re.search(r'\b' + name + r'\s*=\s*"?([A-Za-z0-9]+)', text)
        if flag and flag.group(1).lower() not in ("false", "0"):
            raise RuntimeError("Holder variable must use hard object-reference values, not weak pointers or by-reference pins")
    if array and (not container or container.group(1) != "Array"):
        raise RuntimeError("Holder variable type is not an array")
    if not array and container and container.group(1) != "None":
        raise RuntimeError("Unexpected object reference container")
    return text


def _read_defaults(library, blueprint):
    generated = library.generated_class(blueprint)
    if generated is None or generated.get_path_name() != CLASS_PATH:
        raise RuntimeError("Holder generated class path failed readback")
    cdo = unreal.get_default_object(generated)
    if not isinstance(cdo, unreal.PrimaryDataAsset) or cdo.get_class() != generated:
        raise RuntimeError("Holder CDO is not the expected DataAsset subclass")
    refs = cdo.get_editor_property(VARIABLE)
    if not isinstance(refs, unreal.Array) or len(refs) != REFERENCE_CAP:
        raise RuntimeError("Holder reference-array default length failed readback")
    if any(item is not None for item in refs):
        raise RuntimeError("Holder CDO must contain only null material references")
    return generated, cdo


def author():
    expected = os.environ.get("ZONEFPV_THERMAL_PROJECT_PATH")
    receipt = os.environ.get("ZONEFPV_THERMAL_OFFICIAL_MOD_RECEIPT")
    if not expected or not receipt:
        raise RuntimeError("Explicit project and official mod receipt are required")
    if os.environ.get("ZONEFPV_THERMAL_PACKAGE_ROOT", PACKAGE).rstrip("/") != PACKAGE:
        raise RuntimeError("Holder requires the exact isolated thermal package root")
    project = Path(unreal.Paths.get_project_file_path()).resolve()
    if project != Path(expected).resolve() or Path(unreal.Paths.project_dir()).resolve() != project.parent:
        raise RuntimeError("Unexpected holder authoring project")
    helper_path = ROOT / "mod_namespace.py"
    helper_hash = digest(helper_path)
    spec = importlib.util.spec_from_file_location("zonefpv_holder_owned_mod_namespace", helper_path)
    helper = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(helper)
    namespace = helper.validate_owned_mod(unreal, receipt, str(project))
    if namespace["mount_root"] != "/ZoneFPVThermal":
        raise RuntimeError("Unexpected holder virtual mount")
    engine = unreal.SystemLibrary.get_engine_version()
    if not engine.startswith("5.5."):
        raise RuntimeError("Holder candidate requires UE 5.5")
    source = Path(namespace["content_dir"]) / "Thermal" / f"{ASSET_NAME}.uasset"
    if not source.is_absolute() or source.resolve() != source:
        raise RuntimeError("Redirected holder source package")
    library = unreal.BlueprintEditorLibrary
    for method in ("create_blueprint_asset_with_parent", "get_object_reference_type", "get_array_type",
                   "add_member_variable", "compile_blueprint", "generated_class",
                   "set_blueprint_variable_instance_editable", "set_blueprint_variable_expose_on_spawn",
                   "set_blueprint_variable_expose_to_cinematics"):
        if not callable(getattr(library, method, None)):
            raise RuntimeError(f"Required UE5.5 Blueprint API is unavailable: {method}")
    object_type = library.get_object_reference_type(unreal.MaterialInterface)
    object_pin = _pin_contract(object_type, False)
    array_type = library.get_array_type(object_type)
    array_pin = _pin_contract(array_type, True)
    ledger_path, ledger, snapshot = _ledger(project)
    assets = unreal.EditorAssetLibrary
    existed = _discover_blueprint(assets, source, ASSET_PATH in ledger["assets"])
    if existed:
        prior, _ = _json(SUCCESS_PATH)
        if (prior.get("schema") != 1 or prior.get("state") != "editor_holder_asset_authored"
                or prior.get("project") != str(project) or prior.get("generated_class") != CLASS_PATH
                or prior.get("source_asset") != str(source) or prior.get("reference_cap") != REFERENCE_CAP
                or prior.get("source_asset_sha256") != digest(source)
                or prior.get("author_script_sha256") != digest(__file__)):
            raise RuntimeError("Existing holder lacks matching successful authoring evidence; refusing mutation")
        blueprint = assets.load_asset(ASSET_PATH)
    else:
        blueprint = library.create_blueprint_asset_with_parent(ASSET_PATH, unreal.PrimaryDataAsset)
    if not isinstance(blueprint, unreal.Blueprint) or blueprint.get_path_name() != f"{ASSET_PATH}.{ASSET_NAME}":
        raise RuntimeError("Holder asset is not the expected Blueprint")
    if not existed:
        current = ledger_path.read_bytes() if ledger_path.is_file() else None
        if current != snapshot or ledger_path.resolve() != ledger_path:
            raise RuntimeError("Ownership ledger changed during holder creation")
        if ASSET_PATH not in ledger["assets"]:
            ledger["assets"].append(ASSET_PATH)
            ledger_path.parent.mkdir(parents=True, exist_ok=True)
            ledger_path.write_text(json.dumps(ledger, indent=2) + "\n", encoding="utf-8")
        blueprint.set_editor_property("generate_abstract_class", False)
        blueprint.set_editor_property("generate_const_class", False)
        blueprint.set_editor_property("blueprint_description", "Private thermal reference-holder class; runtime provider still required")
        if library.add_member_variable(blueprint, unreal.Name(VARIABLE), array_type) is not True:
            raise RuntimeError("Could not add the holder material-reference array")
        library.set_blueprint_variable_instance_editable(blueprint, unreal.Name(VARIABLE), False)
        library.set_blueprint_variable_expose_on_spawn(blueprint, unreal.Name(VARIABLE), False)
        library.set_blueprint_variable_expose_to_cinematics(blueprint, unreal.Name(VARIABLE), False)
        library.compile_blueprint(blueprint)
        generated = library.generated_class(blueprint)
        if generated is None or generated.get_path_name() != CLASS_PATH:
            raise RuntimeError("Holder Blueprint did not generate the expected class")
        cdo = unreal.get_default_object(generated)
        if not isinstance(cdo, unreal.PrimaryDataAsset):
            raise RuntimeError("Holder generated CDO has the wrong native parent")
        refs = unreal.Array(unreal.MaterialInterface)
        refs.resize(REFERENCE_CAP)
        cdo.set_editor_property(VARIABLE, refs)
    for name in ("generate_abstract_class", "generate_const_class"):
        if blueprint.get_editor_property(name) is not False:
            raise RuntimeError("Holder must generate a concrete mutable runtime class")
    _read_defaults(library, blueprint)
    if digest(helper_path) != helper_hash or helper.validate_owned_mod(unreal, receipt, str(project)) != namespace:
        raise RuntimeError("Holder namespace/helper changed during authoring")
    if source.resolve() != source:
        raise RuntimeError("Holder source path changed before save")
    if not existed and not assets.save_loaded_asset(blueprint, only_if_is_dirty=False):
        raise RuntimeError("Could not save the owned holder Blueprint")
    if source.resolve() != source or not source.is_file() or source.stat().st_size == 0:
        raise RuntimeError("Saved holder source package is absent, empty or redirected")
    return {
        "schema": 1, "state": "editor_holder_asset_authored", "existing_verified_without_mutation": existed,
        "build_token": os.environ.get("ZONEFPV_THERMAL_BUILD_TOKEN", "manual-authoring"),
        "project": str(project), "engine_version": engine, "asset": f"{ASSET_PATH}.{ASSET_NAME}",
        "generated_class": CLASS_PATH, "parent": "/Script/Engine.PrimaryDataAsset",
        "source_asset": str(source), "source_asset_sha256": digest(source),
        "author_script_sha256": digest(__file__), "namespace_helper_sha256": helper_hash,
        "official_mod_namespace": namespace, "asset_ownership_ledger": str(ledger_path),
        "variable": VARIABLE, "object_pin_export_text": object_pin, "array_pin_export_text": array_pin,
        "reference_type": "/Script/Engine.MaterialInterface hard object reference",
        "reference_cap": REFERENCE_CAP, "default_null_cells": REFERENCE_CAP,
        "capacity_plan": {"original_materials": ORIGINAL_REFERENCE_CAP, "total_pooled_tier_mids": TIER_REFERENCE_CAP,
                          "private_compositor_mid": COMPOSITOR_REFERENCE_CAP},
        "cdo_default_readback_verified": True, "native_static_array_dimension": False,
        "runtime_policy": "One bounded process holder Outer=TransientPackage; no per-flight/world holder. Never expose its reference; verify constructor identity/class/cap before use; clear held cells via holder without dereferencing saved materials. Abandon queues cleanup without native callbacks.",
        "limitations": ["Dynamic array default size is not a compile-time or adversary-proof bound.",
                        "Current SDK compile/cook and generated-class/property survival are unverified.",
                        "A native provider must prove private holder rooting/unrooting, exclusivity and cleanup; no borrowed material root bits may be changed.",
                        "UE4SS array index get/set may grow beyond Num: check exact Num and bounds before any element access.",
                        "No runtime instance, AddToRoot, unroot, material retain/release or forced-GC experiment was performed."],
        "ue_blueprint_compile_verified": False, "ue_cook_succeeded": False,
        "runtime_holder_created": False, "runtime_gc_retention_verified": False,
        "game_compatibility_verified": False,
    }


if __name__ == "__main__":
    try:
        result = author()
        save_status(result)
        unreal.log(f"ZoneFPV holder class authored: {result['generated_class']}; native retention provider still required")
    except Exception:
        save_status({"schema": 1, "state": "holder_authoring_failed",
                     "build_token": os.environ.get("ZONEFPV_THERMAL_BUILD_TOKEN", "manual-authoring"),
                     "ue_cook_succeeded": False, "runtime_gc_retention_verified": False,
                     "error": traceback.format_exc()})
        raise
