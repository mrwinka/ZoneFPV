"""Source-only UE 5.5 commandlet author for the private thermal surface encoder.

Invoke only after the official mod receipt is verified. This script never cooks,
installs, launches the game, or adjusts exposure. An authored asset is not proof
of a compiled shader, a game mount, or correct GBuffer pixels.
"""
from pathlib import Path
import hashlib
import importlib.util
import json
import math
import os
import traceback

import unreal


ROOT = Path(__file__).resolve().parent
PACKAGE = "/ZoneFPVThermal/Thermal"
ASSET_NAME = "M_ThermalEncoder"
ASSET_PATH = f"{PACKAGE}/{ASSET_NAME}"
PARAMETER = "EncodedTemperature"
ENCODED_DEFAULT = (0.65, 0.0625, 0.9375, 1.0)
STATUS_PATH = ROOT / "Saved" / "thermal-encoder-authoring.json"
LEDGER_CREATOR = "ZoneFPV thermal material authoring"
UNSUPPORTED_POLICY = {
    "masked": "leave original material; no opacity-mask preservation",
    "translucent": "leave original material; no translucent GBuffer contract",
    "hair": "leave original material; no hair-strands permutation or tangent model",
    "other_silhouette_dependencies": "skip unless independently proven compatible (two-sided, WPO, displacement)",
}


def digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def save_status(status):
    STATUS_PATH.parent.mkdir(parents=True, exist_ok=True)
    STATUS_PATH.write_text(json.dumps(status, indent=2) + "\n", encoding="utf-8")


def _unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise RuntimeError("Duplicate key in generated-asset ownership ledger")
        result[key] = value
    return result


def ownership_ledger(project_dir, project_path):
    """Use the PP author's existing ledger contract; never adopt an asset."""
    path = project_dir / "Saved" / "ZoneFPVThermal" / "asset-ownership.json"
    if path.resolve() != path:
        raise RuntimeError("Refusing redirected generated-asset ownership ledger")
    ledger = {"schema": 1, "created_by": LEDGER_CREATOR,
              "project": str(project_path), "assets": []}
    snapshot = None
    if path.exists():
        if not path.is_file() or path.stat().st_size > 262144:
            raise RuntimeError("Refusing invalid generated-asset ownership ledger file")
        snapshot = path.read_bytes()
        prior = json.loads(snapshot.decode("utf-8-sig"), object_pairs_hook=_unique_object)
        if (not isinstance(prior, dict) or type(prior.get("schema")) is not int
                or prior.get("schema") != 1 or prior.get("created_by") != LEDGER_CREATOR
                or not isinstance(prior.get("project"), str)
                or Path(prior["project"]).resolve() != project_path
                or not isinstance(prior.get("assets"), list)
                or len(prior["assets"]) > 256
                or any(not isinstance(item, str) for item in prior["assets"])
                or len(set(prior["assets"])) != len(prior["assets"])):
            raise RuntimeError("Refusing invalid generated-asset ownership ledger")
        ledger = prior
    return path, ledger, snapshot


def _read_color(value):
    result = tuple(float(getattr(value, name)) for name in ("r", "g", "b", "a"))
    if any(not math.isfinite(item) for item in result):
        raise RuntimeError("Nonfinite encoder vector readback")
    return result


def _check_color(value):
    actual = _read_color(value)
    if any(abs(a - b) > 0.0001 for a, b in zip(actual, ENCODED_DEFAULT)):
        raise RuntimeError(f"Encoder vector default failed readback: {actual}")


def _optional_pin_readback(library, material, connected, normal_property):
    """UE documents this getter for an active Material Editor, not commandlets.

    None/exception cannot prove a missing commandlet connection. Non-null wrong
    identity is contradictory evidence and is rejected. Acknowledged connection
    calls remain distinct from independent readback and compiler evidence.
    """
    getter = getattr(library, "get_material_property_input_node", None)
    if not callable(getter):
        return {"verified": False, "reason": "getter unavailable"}
    observations = {}
    unavailable = False
    for name, (prop, expected) in connected.items():
        try:
            actual = getter(material, prop)
        except Exception as error:
            return {"verified": False, "reason": f"active-editor getter unavailable: {type(error).__name__}"}
        observations[name] = "expected" if actual == expected else "unavailable" if actual is None else "different"
        if actual is not None and actual != expected:
            raise RuntimeError(f"Contradictory encoder pin readback: {name}")
        unavailable = unavailable or actual is None
    try:
        normal = getter(material, normal_property)
    except Exception as error:
        return {"verified": False, "reason": f"normal getter unavailable: {type(error).__name__}",
                "observations": observations}
    if normal is not None:
        raise RuntimeError("Unexpected encoder Normal input connection")
    return {"verified": not unavailable, "observations": observations,
            "normal_unconnected_observed": True,
            "reason": "one or more commandlet queries returned None" if unavailable else "all queried nodes matched"}


def author():
    expected = os.environ.get("ZONEFPV_THERMAL_PROJECT_PATH")
    receipt = os.environ.get("ZONEFPV_THERMAL_OFFICIAL_MOD_RECEIPT")
    if not expected or not receipt:
        raise RuntimeError("Explicit project path and official mod receipt are required")
    if os.environ.get("ZONEFPV_THERMAL_PACKAGE_ROOT", PACKAGE).rstrip("/") != PACKAGE:
        raise RuntimeError("Encoder package root must be exactly /ZoneFPVThermal/Thermal")
    expected_project = Path(expected).resolve()
    actual_project = Path(unreal.Paths.get_project_file_path()).resolve()
    project_dir = Path(unreal.Paths.project_dir()).resolve()
    if actual_project != expected_project or project_dir != expected_project.parent:
        raise RuntimeError("Refusing an unexpected encoder authoring project")
    helper_path = ROOT / "mod_namespace.py"
    helper_hash = digest(helper_path)
    spec = importlib.util.spec_from_file_location("zonefpv_encoder_owned_mod_namespace", helper_path)
    helper = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(helper)
    namespace = helper.validate_owned_mod(unreal, receipt, str(actual_project))
    if namespace["mount_root"] != "/ZoneFPVThermal":
        raise RuntimeError("Unexpected thermal encoder virtual mount")
    engine = unreal.SystemLibrary.get_engine_version()
    if not engine.startswith("5.5."):
        raise RuntimeError(f"Thermal encoder requires UE 5.5; received {engine}")
    content_dir = Path(namespace["content_dir"])
    source_asset = content_dir / "Thermal" / f"{ASSET_NAME}.uasset"
    if not content_dir.is_absolute() or source_asset.resolve() != source_asset:
        raise RuntimeError("Refusing a redirected encoder source package path")

    library = unreal.MaterialEditingLibrary
    assets = unreal.EditorAssetLibrary
    # Resolve named enums and required callables before any asset mutation.
    material_properties = {
        "material_domain": unreal.MaterialDomain.MD_SURFACE,
        "shading_model": unreal.MaterialShadingModel.MSM_DEFAULT_LIT,
        "blend_mode": unreal.BlendMode.BLEND_OPAQUE,
        "tangent_space_normal": True,
        "two_sided": False,
        "use_material_attributes": False,
    }
    usage = unreal.MaterialUsage.MATUSAGE_SKELETAL_MESH
    property_ids = {name: getattr(unreal.MaterialProperty, "MP_" + name) for name in
                    ("BASE_COLOR", "ROUGHNESS", "SPECULAR", "METALLIC", "EMISSIVE_COLOR", "NORMAL")}
    for method in ("set_material_usage", "recompile_material", "delete_all_material_expressions",
                   "create_material_expression", "connect_material_property",
                   "get_material_default_vector_parameter_value", "get_num_material_expressions",
                   "get_vector_parameter_names", "get_texture_parameter_names"):
        if not callable(getattr(library, method, None)):
            raise RuntimeError(f"Required UE5.5 material API is unavailable: {method}")
    ledger_path, ledger, snapshot = ownership_ledger(project_dir, actual_project)
    discovery_path = ROOT / "asset_discovery.py"
    discovery_hash = digest(discovery_path)
    discovery_spec = importlib.util.spec_from_file_location("zonefpv_encoder_asset_discovery", discovery_path)
    discovery = importlib.util.module_from_spec(discovery_spec)
    discovery_spec.loader.exec_module(discovery)
    existed = discovery.discover_owned_asset(
        unreal, assets, ASSET_PATH, PACKAGE, source_asset, ASSET_PATH in ledger["assets"])
    if not assets.does_directory_exist(PACKAGE) and not assets.make_directory(PACKAGE):
        raise RuntimeError("Could not create the owned encoder package directory")
    material = assets.load_asset(ASSET_PATH) if existed else None
    if existed and material is None:
        raise RuntimeError("Could not load the existing owned encoder asset")
    if not existed:
        material = unreal.AssetToolsHelpers.get_asset_tools().create_asset(
            ASSET_NAME, PACKAGE, unreal.Material, unreal.MaterialFactoryNew())
    if not isinstance(material, unreal.Material):
        raise RuntimeError("Encoder asset has an incompatible type")
    if ASSET_PATH not in ledger["assets"]:
        # Preserve the shared PP ledger. Refuse stale writes, including a newly
        # appeared file, rather than losing the other author's ownership record.
        current = ledger_path.read_bytes() if ledger_path.is_file() else None
        if current != snapshot or ledger_path.resolve() != ledger_path:
            raise RuntimeError("Generated-asset ownership ledger changed during authoring")
        ledger["assets"].append(ASSET_PATH)
        ledger_path.parent.mkdir(parents=True, exist_ok=True)
        ledger_path.write_text(json.dumps(ledger, indent=2) + "\n", encoding="utf-8")

    library.delete_all_material_expressions(material)
    for name, value in material_properties.items():
        material.set_editor_property(name, value)
    # Return value means 'needs_recompile'; False is valid for an existing flag.
    needs_recompile = library.set_material_usage(material, usage)
    if material.get_editor_property("used_with_skeletal_mesh") is not True:
        raise RuntimeError("Skeletal-mesh usage failed readback")

    def expression(cls, x, y):
        node = library.create_material_expression(material, cls, x, y)
        if node is None:
            raise RuntimeError("Could not create encoder material expression")
        return node

    encoded = expression(unreal.MaterialExpressionVectorParameter, -500, 0)
    encoded.set_editor_property("parameter_name", unreal.Name(PARAMETER))
    encoded.set_editor_property("default_value", unreal.LinearColor(*ENCODED_DEFAULT))
    encoded.set_editor_property("use_custom_primitive_data", False)
    roughness = expression(unreal.MaterialExpressionConstant, -500, 200)
    roughness.set_editor_property("r", 0.9)
    zero = expression(unreal.MaterialExpressionConstant, -500, 400)
    zero.set_editor_property("r", 0.0)
    connected = {
        "BASE_COLOR": (property_ids["BASE_COLOR"], encoded),
        "ROUGHNESS": (property_ids["ROUGHNESS"], roughness),
        "SPECULAR": (property_ids["SPECULAR"], zero),
        "METALLIC": (property_ids["METALLIC"], zero),
        "EMISSIVE_COLOR": (property_ids["EMISSIVE_COLOR"], zero),
    }
    for name, (prop, node) in connected.items():
        if library.connect_material_property(node, "", prop) is not True:
            raise RuntimeError(f"Could not connect encoder property: {name}")
    library.recompile_material(material)

    for name, expected_value in material_properties.items():
        if material.get_editor_property(name) != expected_value:
            raise RuntimeError(f"Encoder material property failed readback: {name}")
    if material.get_editor_property("used_with_skeletal_mesh") is not True:
        raise RuntimeError("Skeletal-mesh usage changed during recompile")
    if str(encoded.get_editor_property("parameter_name")) != PARAMETER:
        raise RuntimeError("Encoder vector parameter name failed readback")
    if encoded.get_editor_property("use_custom_primitive_data") is not False:
        raise RuntimeError("Encoder vector unexpectedly uses custom primitive data")
    _check_color(encoded.get_editor_property("default_value"))
    _check_color(library.get_material_default_vector_parameter_value(material, unreal.Name(PARAMETER)))
    for node, expected_value in ((roughness, 0.9), (zero, 0.0)):
        value = float(node.get_editor_property("r"))
        if not math.isfinite(value) or abs(value - expected_value) > 0.0001:
            raise RuntimeError("Encoder surface constant failed readback")
    if library.get_num_material_expressions(material) != 3:
        raise RuntimeError("Unexpected encoder expression count")
    if [str(name) for name in library.get_vector_parameter_names(material)] != [PARAMETER]:
        raise RuntimeError("Unexpected encoder vector parameter inventory")
    if list(library.get_texture_parameter_names(material)):
        raise RuntimeError("Unexpected encoder texture parameter dependency")
    pins = _optional_pin_readback(library, material, connected, property_ids["NORMAL"])
    if digest(helper_path) != helper_hash:
        raise RuntimeError("Owned namespace helper changed during authoring")
    if digest(discovery_path) != discovery_hash:
        raise RuntimeError("Asset discovery helper changed during authoring")
    final_namespace = helper.validate_owned_mod(unreal, receipt, str(actual_project))
    if final_namespace != namespace:
        raise RuntimeError("Owned namespace changed during authoring")
    if source_asset.resolve() != source_asset:
        raise RuntimeError("Encoder source path changed during authoring")
    if not assets.save_loaded_asset(material, only_if_is_dirty=False):
        raise RuntimeError("Could not save generated thermal encoder material")
    if source_asset.resolve() != source_asset or not source_asset.is_file() or source_asset.stat().st_size == 0:
        raise RuntimeError(f"The saved encoder material package is absent or redirected: {source_asset}")
    return {
        "schema": 1, "state": "editor_encoder_asset_authored",
        "build_token": os.environ.get("ZONEFPV_THERMAL_BUILD_TOKEN", "manual-authoring"),
        "engine_version": engine, "project": str(actual_project),
        "material": f"{ASSET_PATH}.{ASSET_NAME}", "package_root": PACKAGE,
        "asset_ownership_ledger": str(ledger_path), "official_mod_namespace": namespace,
        "namespace_helper_sha256": helper_hash, "author_script_sha256": digest(__file__),
        "asset_discovery_sha256": discovery_hash,
        "source_material": str(source_asset), "source_material_sha256": digest(source_asset),
        "parameter": PARAMETER, "vector_default": list(ENCODED_DEFAULT),
        "surface_defaults": {"roughness": 0.9, "specular": 0.0, "metallic": 0.0, "emissive": 0.0},
        "material_properties_readback_verified": True, "skeletal_usage_readback_verified": True,
        "usage_needs_recompile_return": needs_recompile,
        "connection_acknowledgements_verified": True,
        "connected_properties": list(connected), "independent_pin_readback": pins,
        "normal_input_authored": False, "normal_texture_dependencies": [],
        "unsupported_material_policy": UNSUPPORTED_POLICY,
        "runtime_mid_plan": "four tier MIDs per generation; original per-slot leases and retention remain required",
        "ue_material_compile_verified": False, "ue_cook_succeeded": False,
        "game_compatibility_verified": False, "live_visual_qa_verified": False,
    }


if __name__ == "__main__":
    try:
        result = author()
        save_status(result)
        unreal.log(f"ZoneFPV encoder authored: {result['material']}; compile/cook/visual verification still required")
    except Exception:
        save_status({"schema": 1, "state": "encoder_authoring_failed",
                     "build_token": os.environ.get("ZONEFPV_THERMAL_BUILD_TOKEN", "manual-authoring"),
                     "ue_material_compile_verified": False, "ue_cook_succeeded": False,
                     "game_compatibility_verified": False, "error": traceback.format_exc()})
        raise
