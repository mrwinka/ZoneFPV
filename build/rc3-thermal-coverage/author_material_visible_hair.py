"""Run only through this project's UnrealEditor-Cmd Python commandlet.

Creates an editor asset, not a game-ready or installed material. The separate
cook step must succeed before any cooked output is considered available.
Official API contract: UE 5.5 MaterialEditingLibrary, MaterialExpressionCustom,
CustomInput, MaterialExpressionSceneTexture, SceneTextureId, BlendableLocation.
"""
from pathlib import Path
import hashlib
import importlib.util
import faulthandler
import json
import math
import os
import re
import traceback

import unreal


ROOT = Path(__file__).resolve().parents[2] / "tools" / "thermal-material"
PACKAGE = os.environ.get("ZONEFPV_THERMAL_PACKAGE_ROOT", "/Game/ZoneFPV/Thermal").rstrip("/")
ASSET_NAME = "M_PP_ThermalStencilComposite"
ASSET_PATH = f"{PACKAGE}/{ASSET_NAME}"
STATUS_PATH = ROOT / "Saved" / "thermal-authoring.json"
SUPPORTED_MODES = [3, 4, 5, 6, 7, 8, 9, 11, 13, 14, 15]
SCALARS = {
    "ThermalMode": 3.0,
    "StencilID": 241.0,
    "VolumeStrength": 0.18,
    "WorldFloor": 0.10,
    "WorldCeiling": 0.46,
}
SCENE_BUFFER_UV_CODE = "return ViewportUVToSceneTextureUV(GetViewportUV(Parameters), 26);"
SCENE_BUFFER_UV_INPUTS = ("WorldNormal", "SceneDepth", "CustomDepth", "CustomStencil",
                          "SurfaceBaseColor", "SurfaceRoughness", "SurfaceMetallic", "SurfaceAO", "SurfaceModel")
_fault_log = None


def trace(stage):
    """Persist the last boundary even if a native editor API terminates Python."""
    token = os.environ.get("ZONEFPV_THERMAL_BUILD_TOKEN", "")
    if not re.fullmatch(r"[0-9a-f]{32}", token):
        return
    saved = ROOT / "Saved"
    saved.mkdir(parents=True, exist_ok=True)
    (saved / f"thermal-trace-{token}.json").write_text(json.dumps(
        {"schema": 1, "build_token": token, "pid": os.getpid(), "stage": stage}
    ) + "\n", encoding="utf-8")
    logger = getattr(unreal, "log", None)
    if callable(logger):
        logger(f"ZoneFPV author stage: {stage}")


def save_status(status):
    STATUS_PATH.parent.mkdir(parents=True, exist_ok=True)
    STATUS_PATH.write_text(json.dumps(status, indent=2) + "\n", encoding="utf-8")


def ownership_ledger(project_dir, project_path):
    path = project_dir / "Saved" / "ZoneFPVThermal" / "asset-ownership.json"
    ledger = {"schema": 1, "created_by": "ZoneFPV thermal material authoring",
              "project": str(project_path), "assets": []}
    if path.is_file():
        prior = json.loads(path.read_text(encoding="utf-8-sig"))
        if (prior.get("schema") != 1 or prior.get("created_by") != ledger["created_by"]
                or Path(prior.get("project", "")).resolve() != project_path
                or not isinstance(prior.get("assets"), list)
                or any(not isinstance(asset, str) for asset in prior["assets"])):
            raise RuntimeError("Refusing an invalid generated-asset ownership ledger")
        ledger = prior
    return path, ledger


def discover_owned_asset(assets, asset_path, package, source_asset, owned):
    path = ROOT / "asset_discovery.py"
    spec = importlib.util.spec_from_file_location("zonefpv_pp_asset_discovery", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.discover_owned_asset(unreal, assets, asset_path, package, source_asset, owned, trace)


def connect_scene_buffer_uv(library, expression, nodes):
    """Map output viewport pixels to the scene buffer, without changing Input0.

    Pinned SDK MaterialTemplate.ush GetViewportUV uses PostProcessOutput's
    viewport; ViewportUVToSceneTextureUV(..., 26) uses ViewportUVToBufferUV.
    Its implicit non-PostProcessInput UV instead uses raw output SVPosition.
    Read the documented expression input-name API before using the UV pin.
    """
    for name in SCENE_BUFFER_UV_INPUTS:
        actual = list(library.get_material_expression_input_names(nodes[name]))
        if actual != ["UVs"]:
            raise RuntimeError(f"Scene texture coordinate input pins failed readback: {name}: {actual}")
    uv = expression(unreal.MaterialExpressionCustom, -1200, 360)
    uv.set_editor_property("description", "Scene buffer UV from post-process output viewport")
    uv.set_editor_property("code", SCENE_BUFFER_UV_CODE)
    uv.set_editor_property("output_type", unreal.CustomMaterialOutputType.CMOT_FLOAT2)
    uv.set_editor_property("inputs", [])
    for name in SCENE_BUFFER_UV_INPUTS:
        if not library.connect_material_expressions(uv, "", nodes[name], "UVs"):
            raise RuntimeError(f"Could not connect scene buffer coordinates: {name}")
    return uv


def readback_visible_hair_graph(composite, uv, nodes, scene_inputs, code):
    # In-memory native UObject readback after recompile and again after save;
    # not a claim of independent deserialize or GPU permutation inspection.
    actual_code = str(composite.get_editor_property("code"))
    if actual_code != code or composite.get_editor_property("output_type") != unreal.CustomMaterialOutputType.CMOT_FLOAT3:
        raise RuntimeError("VisibleHair custom code/output readback mismatch")
    if str(uv.get_editor_property("code")) != SCENE_BUFFER_UV_CODE or uv.get_editor_property("output_type") != unreal.CustomMaterialOutputType.CMOT_FLOAT2:
        raise RuntimeError("VisibleHair shared UV readback mismatch")
    texture_ids = {}
    for name, expected in scene_inputs:
        actual = nodes[name].get_editor_property("scene_texture_id")
        if actual != expected or nodes[name].get_editor_property("filtered") is not False:
            raise RuntimeError("VisibleHair scene binding/filter readback mismatch: " + name)
        texture_ids[name] = str(actual)
    return {"code_normalized_utf8_sha256": hashlib.sha256(actual_code.encode("utf-8")).hexdigest(),
            "scene_textures_actual": texture_ids, "all_scene_textures_unfiltered": True,
            "uv_code_actual": str(uv.get_editor_property("code")),
            "readback_source": "native_in_memory_expression_properties_after_recompile_and_after_save",
            "independent_deserialize_verified": False}


def author():
    trace("project_guard")
    project_dir = Path(unreal.Paths.project_dir()).resolve()
    expected_project = Path(os.environ.get(
        "ZONEFPV_THERMAL_PROJECT_PATH", str(ROOT / "ZoneFPVThermal.uproject")
    )).resolve()
    actual_project = Path(unreal.Paths.get_project_file_path()).resolve()
    if actual_project != expected_project or project_dir != expected_project.parent:
        raise RuntimeError(f"Refusing to modify an unexpected project: {actual_project}")
    isolated_plugin = re.fullmatch(r"/ZoneFPVThermal(?:/[A-Za-z0-9_]+)*", PACKAGE)
    private_game = re.fullmatch(r"/Game/ZoneFPV/Thermal(?:/[A-Za-z0-9_]+)*", PACKAGE)
    if not (isolated_plugin or private_game):
        raise RuntimeError(f"Only the isolated thermal package namespace is writable: {PACKAGE}")
    official_namespace = None
    namespace_helper_hash = None
    official_receipt = os.environ.get("ZONEFPV_THERMAL_OFFICIAL_MOD_RECEIPT")
    if official_receipt:
        if not isolated_plugin:
            raise RuntimeError("Official mod receipt requires the isolated plugin namespace")
        helper_path = ROOT / "mod_namespace.py"
        namespace_helper_hash = hashlib.sha256(helper_path.read_bytes()).hexdigest()
        spec = importlib.util.spec_from_file_location("zonefpv_owned_mod_namespace", helper_path)
        helper = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(helper)
        trace("owned_namespace_query")
        official_namespace = helper.validate_owned_mod(unreal, official_receipt, str(actual_project))
        if official_namespace["mount_root"] != "/ZoneFPVThermal":
            raise RuntimeError("Unexpected thermal mod virtual root")
    elif isolated_plugin:
        descriptor = project_dir / "Plugins" / "ZoneFPVThermal" / "ZoneFPVThermal.uplugin"
        if not descriptor.is_file() or json.loads(descriptor.read_text(encoding="utf-8-sig")).get(
            "CreatedBy"
        ) != "ZoneFPV thermal material authoring":
            raise RuntimeError("The selected plugin mount is not managed by this authoring tool")
    engine = unreal.SystemLibrary.get_engine_version()
    if not engine.startswith("5.5."):
        raise RuntimeError(f"This material project requires UE 5.5; received {engine}")
    shader = ROOT / "thermal_composite.hlsl"
    code = shader.read_text(encoding="utf-8")
    library = unreal.MaterialEditingLibrary
    assets = unreal.EditorAssetLibrary
    ledger_path, ledger = ownership_ledger(project_dir, actual_project)
    relative = PACKAGE[len("/ZoneFPVThermal"):].lstrip("/") if isolated_plugin else PACKAGE[len("/Game/"):]
    content_dir = (Path(official_namespace["content_dir"]) if official_namespace else
                   project_dir / "Plugins" / "ZoneFPVThermal" / "Content" if isolated_plugin else project_dir / "Content")
    source_asset = content_dir / relative / f"{ASSET_NAME}.uasset"
    existed = discover_owned_asset(assets, ASSET_PATH, PACKAGE, source_asset, ASSET_PATH in ledger["assets"])
    trace("owned_asset_exists" if existed else "new_asset_absent")
    if existed and ASSET_PATH not in ledger["assets"]:
        raise RuntimeError(f"Refusing to overwrite an existing unmanaged asset: {ASSET_PATH}")
    if not assets.does_directory_exist(PACKAGE) and not assets.make_directory(PACKAGE):
        raise RuntimeError(f"Could not create generated asset directory: {PACKAGE}")
    trace("load_owned_asset" if existed else "create_owned_asset")
    material = assets.load_asset(ASSET_PATH) if existed else None
    if existed and material is None:
        raise RuntimeError(f"Could not load the existing owned asset: {ASSET_PATH}")
    if not existed:
        material = unreal.AssetToolsHelpers.get_asset_tools().create_asset(
            ASSET_NAME, PACKAGE, unreal.Material, unreal.MaterialFactoryNew()
        )
    if not isinstance(material, unreal.Material):
        raise RuntimeError(f"Generated material path has an incompatible asset: {ASSET_PATH}")
    if ASSET_PATH not in ledger["assets"]:
        ledger["assets"].append(ASSET_PATH)
        ledger_path.parent.mkdir(parents=True, exist_ok=True)
        ledger_path.write_text(json.dumps(ledger, indent=2) + "\n", encoding="utf-8")

    # Only the one generated material in this dedicated project is rebuilt.
    trace("delete_existing_expressions")
    library.delete_all_material_expressions(material)
    # The world branch must run outside the stencil too, so stencil gating is
    # performed explicitly inside the shader rather than hardware stencil-test.
    material_properties = {
        "material_domain": unreal.MaterialDomain.MD_POST_PROCESS,
        "shading_model": unreal.MaterialShadingModel.MSM_UNLIT,
        "blendable_location": unreal.BlendableLocation.BL_SCENE_COLOR_AFTER_TONEMAPPING,
        "blendable_priority": 100,
        "blendable_output_alpha": False,
        "disable_pre_exposure_scale": True,
        "enable_stencil_test": False,
    }
    for name, value in material_properties.items():
        trace("set_material_property:" + name)
        material.set_editor_property(name, value)

    def expression(cls, x, y):
        trace("create_expression:" + str(cls))
        result = library.create_material_expression(material, cls, x, y)
        if result is None:
            raise RuntimeError(f"Failed to create material expression: {cls}")
        return result

    scene_inputs = [
        ("SceneColor", unreal.SceneTextureId.PPI_POST_PROCESS_INPUT0),
        ("WorldNormal", unreal.SceneTextureId.PPI_WORLD_NORMAL),
        ("SceneDepth", unreal.SceneTextureId.PPI_SCENE_DEPTH),
        ("CustomDepth", unreal.SceneTextureId.PPI_CUSTOM_DEPTH),
        ("CustomStencil", unreal.SceneTextureId.PPI_CUSTOM_STENCIL),
        ("SurfaceBaseColor", unreal.SceneTextureId.PPI_STORED_BASE_COLOR),
        ("SurfaceRoughness", unreal.SceneTextureId.PPI_ROUGHNESS),
        ("SurfaceMetallic", unreal.SceneTextureId.PPI_METALLIC),
        ("SurfaceAO", unreal.SceneTextureId.PPI_MATERIAL_AO),
        ("SurfaceModel", unreal.SceneTextureId.PPI_SHADING_MODEL_ID),
    ]
    nodes = {}
    for index, (name, texture_id) in enumerate(scene_inputs):
        node = expression(unreal.MaterialExpressionSceneTexture, -900, index * 180)
        node.set_editor_property("scene_texture_id", texture_id)
        node.set_editor_property("filtered", False)
        node.set_editor_property("desc", name)
        nodes[name] = node
    nodes["CameraVector"] = expression(unreal.MaterialExpressionCameraVectorWS, -900, 1080)
    for index, (name, value) in enumerate(SCALARS.items()):
        node = expression(unreal.MaterialExpressionScalarParameter, -600, index * 160)
        node.set_editor_property("parameter_name", unreal.Name(name))
        node.set_editor_property("default_value", value)
        nodes[name] = node

    composite = expression(unreal.MaterialExpressionCustom, -100, 100)
    composite.set_editor_property("description", "Original-material per-pixel apparent-temperature compositor")
    composite.set_editor_property("code", code)
    composite.set_editor_property("output_type", unreal.CustomMaterialOutputType.CMOT_FLOAT3)
    custom_inputs = []
    for name in nodes:
        item = unreal.CustomInput()
        item.set_editor_property("input_name", unreal.Name(name))
        custom_inputs.append(item)
    trace("set_custom_inputs")
    composite.set_editor_property("inputs", custom_inputs)
    expected_inputs = list(nodes)
    actual_inputs = list(library.get_material_expression_input_names(composite))
    if actual_inputs != expected_inputs:
        raise RuntimeError(f"Generated custom input pins failed readback: {actual_inputs}")
    trace("connect_scene_buffer_uv")
    uv = connect_scene_buffer_uv(library, expression, nodes)
    for name, node in nodes.items():
        trace("connect_input:" + name)
        if not library.connect_material_expressions(node, "", composite, name):
            raise RuntimeError(f"Could not connect custom material input: {name}")
    if not library.connect_material_property(composite, "", unreal.MaterialProperty.MP_EMISSIVE_COLOR):
        raise RuntimeError("Could not connect thermal compositor output")

    trace("recompile_material")
    library.recompile_material(material)
    generated_readback = readback_visible_hair_graph(composite, uv, nodes, scene_inputs, code)
    trace("readback_properties_and_scalars")
    for name, value in material_properties.items():
        if material.get_editor_property(name) != value:
            raise RuntimeError(f"Generated material property failed readback: {name}")
    for name, value in SCALARS.items():
        actual = library.get_material_default_scalar_parameter_value(material, unreal.Name(name))
        if not math.isfinite(actual) or abs(actual - value) > 0.0001:
            raise RuntimeError(f"Generated scalar parameter failed readback: {name}: {actual}")
    trace("save_material")
    if not assets.save_loaded_asset(material, only_if_is_dirty=False):
        raise RuntimeError("Could not save generated thermal compositor material")
    if not source_asset.is_file():
        raise RuntimeError(f"The saved material package is absent: {source_asset}")
    if readback_visible_hair_graph(composite, uv, nodes, scene_inputs, code) != generated_readback:
        raise RuntimeError("VisibleHair graph drift after save")
    trace("saved_source_file_verified")
    return {
        "schema": 1,
        "state": "editor_asset_authored",
        "build_token": os.environ.get("ZONEFPV_THERMAL_BUILD_TOKEN", "manual-authoring"),
        "engine_version": engine,
        "project": str(actual_project),
        "asset_ownership_ledger": str(ledger_path),
        "package_root": PACKAGE,
        "material": f"{ASSET_PATH}.{ASSET_NAME}",
        "hlsl_sha256": hashlib.sha256(shader.read_bytes()).hexdigest(),
        "author_script_sha256": hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
        "source_material": str(source_asset),
        "source_material_sha256": hashlib.sha256(source_asset.read_bytes()).hexdigest(),
        "custom_input_names": expected_inputs,
        "scene_textures": {name: str(texture_id) for name, texture_id in scene_inputs},
        "scene_buffer_coordinates": {
            "code": SCENE_BUFFER_UV_CODE,
            "output_type": "CMOT_FLOAT2",
            "targets": list(SCENE_BUFFER_UV_INPUTS),
            "input_pin": "UVs",
            "scene_color_default_uv_preserved": True,
        },
        "supported_modes": SUPPORTED_MODES,
        "scalar_defaults": SCALARS,
        "rendering_contract": "original-material-temperature/6",
        "temporary_diagnostic_mode": {"id": 15, "name": "Coverage diagnostic", "changes_write_authority": False},
        "surface_temperature_inputs": ["SurfaceBaseColor", "SurfaceRoughness", "SurfaceMetallic", "SurfaceAO", "SurfaceModel"],
        "temperature_model": "Art-directed warm clothing and cooler equipment with continuously compressed StoredBaseColor26, normal and AO detail. Metallic is a weak texture cue, never a temperature-class override. Only Eye gets optical response; visible radiance lifts highlights including fire cores, lamps and bright walls. No physical temperature data or emissive-source identification.",
        "temperature_tags": {"skin": 241, "clothing": 242, "gear": 243, "metal": 244},
        "original_target_materials_unchanged": True,
        "foreign_visible_stencil_collision_possible": True,
        "blendable_location": "BL_SCENE_COLOR_AFTER_TONEMAPPING",
        "disable_pre_exposure_scale": True,
        "material_properties_readback_verified": True,
        "visible_hair_graph_readback": generated_readback,
        "official_mod_namespace": official_namespace,
        "namespace_helper_sha256": namespace_helper_hash,
        "asset_discovery_sha256": hashlib.sha256((ROOT / "asset_discovery.py").read_bytes()).hexdigest(),
        "cook_map": "/Engine/Maps/Entry",
        "cook_map_available": bool(assets.does_asset_exist("/Engine/Maps/Entry")),
        "ue_material_compile_verified": False,
        "ue_cook_succeeded": False,
        "game_compatibility_verified": False,
        "live_visual_qa_verified": False,
    }


if __name__ == "__main__":
    try:
        token = os.environ.get("ZONEFPV_THERMAL_BUILD_TOKEN", "")
        if re.fullmatch(r"[0-9a-f]{32}", token):
            (ROOT / "Saved").mkdir(parents=True, exist_ok=True)
            _fault_log = (ROOT / "Saved" / f"thermal-fault-{token}.log").open("w", encoding="utf-8")
            faulthandler.enable(file=_fault_log, all_threads=True)
        trace("script_entered")
        result = author()
        if os.environ.get("ZONEFPV_THERMAL_INCLUDE_ENCODER") == "1":
            trace("import_encoder")
            encoder_path = ROOT / "author_encoder.py"
            encoder_spec = importlib.util.spec_from_file_location("zonefpv_owned_thermal_encoder", encoder_path)
            encoder_module = importlib.util.module_from_spec(encoder_spec)
            encoder_spec.loader.exec_module(encoder_module)
            trace("author_encoder")
            encoder_result = encoder_module.author()
            encoder_module.save_status(encoder_result)
            result["encoder"] = encoder_result
        save_status(result)
        trace("bundle_status_saved")
        unreal.log(f"ZoneFPV thermal material authored: {result['material']}; cooking still required")
    except Exception:
        failure = {
            "schema": 1,
            "state": "authoring_failed",
            "build_token": os.environ.get("ZONEFPV_THERMAL_BUILD_TOKEN", "manual-authoring"),
            "ue_cook_succeeded": False,
            "game_compatibility_verified": False,
            "error": traceback.format_exc(),
        }
        save_status(failure)
        raise
