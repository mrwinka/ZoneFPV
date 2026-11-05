"""Guarded, absent-only SDK author for the required empty GameFeatureData.

Import is inert outside the editor. A root-reviewed request is an explicit input,
not engine authority. No game launch, cook, descriptor edit or existing-asset
adoption is performed. Failure retains its intent and any partial new package.
"""
from pathlib import Path
import hashlib
import importlib.util
import json
import os
import re
import sys


ROOT = Path(__file__).resolve().parent
PROJECT = Path("D:/EpicGames/STALKER2ZoneKit/Stalker2/Stalker2.uproject")
BUILD = ROOT.parent.parent / "build/rc3-game-feature-data"
CREATION = ROOT.parent.parent / "build/rc3-night/official-mod-creation.json"
COOK3 = ROOT.parent.parent / "build/rc3-night/official-cook3/snapshot.json"
HELPER = ROOT / "mod_namespace.py"
MOD = "ZoneFPVThermal"
PACKAGE = "/ZoneFPVThermal/ZoneFPVThermal"
OBJECT = PACKAGE + ".ZoneFPVThermal"
CLASS = "/Script/GameFeatures.GameFeatureData"
DESCRIPTOR_HASH = "c90721f8d005c61d559c1e2ec13fef37c62ca24bf5e5bd4ac275f8074f50902e"
EVIDENCE_HASHES = {
    "creation": "92b080b69dd4568fcad02c9d9f8ac39578bb3cacf1af134ebf6c28dd3d011e8f",
    "cook3": "4f262d821a2810fc169553c4e2d3f0dcd2dfe03341edfe9c2245a8b9afea71b3",
    "namespace_helper": "6b446ed85216efa63a963f8166f88cd297ae0498238e7ada7f372fdedaa020ba",
}
ORIGINALS = {
    "M_PP_ThermalComposite.uasset": "e44881682f14a80faeec91cb753b0c8d5262cde6fa02da7cbe82294b8a3f4fb7",
    "M_ThermalEncoder.uasset": "d0da3a497f5d291b156d2e2151a22ec867b5eac83ae743301e8312123a278f2c",
    "BP_ThermalRetentionHolder.uasset": "e372a967c5705c6b884ade00510e0333efa2e2b0d13cd6647e6d5ce04bf904e3",
}


def _path(value, *, file=False, absent=False):
    path = Path(value)
    if not path.is_absolute() or ".." in path.parts:
        raise RuntimeError("Explicit absolute path required")
    for item in (path, *path.parents):
        if item.exists() or item.is_symlink():
            info = item.lstat()
            if item.is_symlink() or getattr(info, "st_file_attributes", 0) & 0x400:
                raise RuntimeError("Redirected/reparse authoring path")
    if path.resolve() != path:
        raise RuntimeError("Redirected authoring path")
    if file and not path.is_file():
        raise RuntimeError("Missing authoring input")
    if absent and path.exists():
        raise RuntimeError("Existing authoring output; refusing overwrite/adoption")
    return path


def digest(path):
    path = _path(path, file=True)
    return hashlib.sha256(path.read_bytes()).hexdigest()


def _pairs(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise RuntimeError("Duplicate evidence field")
        result[key] = value
    return result


def _json(path):
    path = _path(path, file=True)
    with path.open("rb") as stream:
        raw = stream.read(262145)
    if len(raw) > 262144:
        raise RuntimeError("Oversized authoring evidence")
    value = json.loads(raw.decode("utf-8-sig"), object_pairs_hook=_pairs)
    if not isinstance(value, dict):
        raise RuntimeError("Expected evidence object")
    return value, hashlib.sha256(raw).hexdigest()


def _write_new(path, value):
    _path(path, absent=True)
    raw = (json.dumps(value, indent=2) + "\n").encode("utf-8")
    with path.open("xb") as stream:
        stream.write(raw)
        stream.flush()
        os.fsync(stream.fileno())
    if path.read_bytes() != raw:
        raise RuntimeError("Authoring evidence write verification failed")


def _fixed_inputs():
    descriptor = PROJECT.parent / f"Mods/{MOD}/{MOD}.uplugin"
    entries = {
        "project": PROJECT, "descriptor": descriptor, "creation": CREATION,
        "cook3": COOK3, "namespace_helper": HELPER, "author": Path(__file__).resolve(),
    }
    for name, expected in EVIDENCE_HASHES.items():
        if digest(entries[name]) != expected:
            raise RuntimeError("Original frozen evidence changed: " + name)
    creation, _ = _json(CREATION)
    if (creation.get("state") != "official_mod_created"
            or creation.get("descriptor_sha256") != DESCRIPTOR_HASH):
        raise RuntimeError("Wrong original official creation lineage")
    entries["creation_log"] = Path(creation["creation_log"])
    for name in ORIGINALS:
        entries[name] = descriptor.parent / "Content/Thermal" / name
    # This receipt is itself pinned above; follow only its finite frozen files.
    cook3, _ = _json(COOK3)
    files = cook3.get("files")
    if not isinstance(files, list) or not files or len(files) > 64:
        raise RuntimeError("Wrong frozen cook3 file inventory")
    for item in files:
        if not isinstance(item, dict):
            raise RuntimeError("Wrong frozen cook3 file entry")
        relative, source, expected = item.get("relative_path"), item.get("source"), item.get("sha256")
        if (not isinstance(relative, str) or not relative or ".." in Path(relative).parts
                or Path(relative).is_absolute() or "cook3::" + relative in entries
                or not isinstance(source, str) or not isinstance(expected, str)
                or not re.fullmatch(r"[0-9a-f]{64}", expected)):
            raise RuntimeError("Wrong frozen cook3 file entry")
        snapshot = _path(COOK3.parent / relative, file=True)
        if digest(snapshot) != expected:
            raise RuntimeError("Original cook3 artifact changed: " + relative)
        entries["cook3::" + relative] = snapshot
        # Archived AppData logs are virtualized per host process; do not follow
        # those historical source paths. Preserve their immutable copies above.
        # SDK-owned original cooked/staged/response files must also stay intact.
        source = Path(source)
        if source.is_relative_to(PROJECT.parent.parent):
            source = _path(source, file=True)
            if digest(source) != expected:
                raise RuntimeError("Original SDK cook3 artifact changed: " + relative)
            entries["cook3-sdk::" + relative] = source
    return entries


def build_request(token, mode):
    """Return a request for root to save exclusively; never writes a file."""
    if not re.fullmatch(r"[0-9a-f]{32}", token) or mode not in ("ValidateOnly", "AuthorOnly"):
        raise RuntimeError("Invalid fresh token/mode")
    return {"schema": 1, "state": "gfd_authoring_request", "token": token, "mode": mode,
            "project": str(PROJECT),
            "pins": {name: {"path": str(path), "sha256": digest(path)}
                     for name, path in _fixed_inputs().items()}}


def _check_pins(request, request_path, request_hash):
    _, current = _json(request_path)
    if current != request_hash:
        raise RuntimeError("Authoring request changed")
    paths = _fixed_inputs()
    pins = request.get("pins")
    if not isinstance(pins, dict) or set(pins) != set(paths):
        raise RuntimeError("Wrong fixed authoring input inventory")
    for name, path in paths.items():
        pin = pins[name]
        if (not isinstance(pin, dict) or set(pin) != {"path", "sha256"}
                or pin["path"] != str(path)
                or not isinstance(pin["sha256"], str)
                or not re.fullmatch(r"[0-9a-f]{64}", pin["sha256"])
                or digest(path) != pin["sha256"]):
            raise RuntimeError("Protected authoring input changed: " + name)
    if digest(paths["descriptor"]) != DESCRIPTOR_HASH:
        raise RuntimeError("SDK descriptor differs from original namespace lineage")
    for name, expected in ORIGINALS.items():
        if digest(paths[name]) != expected:
            raise RuntimeError("Original thermal source asset changed: " + name)
    return paths


def _load_helper():
    spec = importlib.util.spec_from_file_location("zonefpv_gfd_namespace", HELPER)
    module = importlib.util.module_from_spec(spec)
    previous = sys.dont_write_bytecode
    try:
        sys.dont_write_bytecode = True
        spec.loader.exec_module(module)
    finally:
        sys.dont_write_bytecode = previous
    return module


def _empty(asset):
    for name in ("actions", "primary_asset_types_to_scan"):
        value = asset.get_editor_property(name)
        if value is None or isinstance(value, (str, bytes)) or len(value) != 0:
            raise RuntimeError("GameFeatureData array is not freshly empty: " + name)


def _asset_proof(unreal, asset):
    if (asset is None or asset.get_path_name() != OBJECT
            or asset.get_class().get_path_name() != CLASS
            or unreal.GameFeatureData.get_plugin_name(asset) != MOD):
        raise RuntimeError("Exact GameFeatureData class/path/plugin proof failed")
    _empty(asset)


def _new_source_absent(source):
    _path(source, absent=True)
    for suffix in (".uexp", ".ubulk", ".uptnl"):
        _path(source.with_suffix(suffix), absent=True)


def author(unreal, request_path):
    request_path = _path(request_path, file=True)
    request, request_hash = _json(request_path)
    if (set(request) != {"schema", "state", "token", "mode", "project", "pins"}
            or type(request.get("schema")) is not int or request["schema"] != 1
            or request.get("state") != "gfd_authoring_request"
            or not isinstance(request.get("token"), str)
            or not re.fullmatch(r"[0-9a-f]{32}", request["token"])
            or request.get("mode") not in ("ValidateOnly", "AuthorOnly")
            or request.get("project") != str(PROJECT)):
        raise RuntimeError("Invalid fixed GameFeatureData authoring request")
    attempt = BUILD / ("attempt-" + request["token"])
    if request_path != attempt / "request.json":
        raise RuntimeError("Request is outside exact owned attempt namespace")
    _path(attempt)
    intent_path, result_path, ledger_path = [attempt / name for name in ("intent.json", "result.json", "ownership.json")]
    for path in (intent_path, result_path, ledger_path):
        _path(path, absent=True)
    status = {"schema": 1, "token": request["token"], "mode": request["mode"],
              "request_sha256": request_hash, "runtime_installed": False,
              "game_launched": False, "cook_performed": False}
    # Intent is created after input verification, before any Unreal callback.
    paths = _check_pins(request, request_path, request_hash)
    _write_new(intent_path, {**status, "state": "gfd_authoring_intent", "asset": OBJECT,
                            "source_expected_absent": str(PROJECT.parent / f"Mods/{MOD}/Content/{MOD}.uasset")})
    try:
        helper = _load_helper()
        namespace = helper.validate_owned_mod(unreal, str(CREATION), str(PROJECT))
        if namespace["mount_root"] != "/ZoneFPVThermal":
            raise RuntimeError("Wrong GameFeatureData SDK namespace")
        source = Path(namespace["content_dir"]) / f"{MOD}.uasset"
        _new_source_absent(source)
        engine = unreal.SystemLibrary.get_engine_version()
        if not isinstance(engine, str) or not engine.startswith("5.5."):
            raise RuntimeError("GameFeatureData author requires actual SDK UE5.5")
        assets = unreal.EditorAssetLibrary
        exists = assets.does_asset_exist(PACKAGE)
        if type(exists) is not bool or exists:
            raise RuntimeError("Existing/unknown GameFeatureData registry asset; no adoption")
        klass = unreal.load_class(None, CLASS)
        if klass is None or klass.get_path_name() != CLASS:
            raise RuntimeError("Exact SDK GameFeatureData class unavailable")
        _check_pins(request, request_path, request_hash)
        _new_source_absent(source)
        if request["mode"] == "ValidateOnly":
            status.update(state="gfd_validated_no_asset_written", asset=OBJECT, asset_class=CLASS,
                          engine_version=engine, namespace=namespace, protected_inputs=request["pins"])
        else:
            factory = unreal.DataAssetFactory()
            factory.set_editor_property("data_asset_class", klass)
            if factory.get_editor_property("data_asset_class") != klass:
                raise RuntimeError("DataAssetFactory exact class readback failed")
            _check_pins(request, request_path, request_hash)
            _new_source_absent(source)
            if assets.does_asset_exist(PACKAGE) is not False:
                raise RuntimeError("GameFeatureData appeared before create")
            asset = unreal.AssetToolsHelpers.get_asset_tools().create_asset(MOD, "/ZoneFPVThermal", klass, factory)
            _check_pins(request, request_path, request_hash)
            _asset_proof(unreal, asset)
            for name in ("actions", "primary_asset_types_to_scan"):
                asset.set_editor_property(name, [])
                _asset_proof(unreal, asset)
                _check_pins(request, request_path, request_hash)
            final_namespace = helper.validate_owned_mod(unreal, str(CREATION), str(PROJECT))
            if final_namespace != namespace:
                raise RuntimeError("Namespace changed before GameFeatureData save")
            _check_pins(request, request_path, request_hash)
            _new_source_absent(source)
            if assets.save_loaded_asset(asset, only_if_is_dirty=False) is not True:
                raise RuntimeError("GameFeatureData package save failed")
            _check_pins(request, request_path, request_hash)
            _path(source, file=True)
            if source.stat().st_size == 0:
                raise RuntimeError("Saved GameFeatureData source is empty")
            for suffix in (".uexp", ".ubulk", ".uptnl"):
                _path(source.with_suffix(suffix), absent=True)
            _asset_proof(unreal, asset)
            if assets.does_asset_exist(PACKAGE) is not True:
                raise RuntimeError("Saved GameFeatureData registry readback failed")
            # Load the just-owned saved package and repeat semantic readback.
            loaded = assets.load_asset(PACKAGE)
            _asset_proof(unreal, loaded)
            _check_pins(request, request_path, request_hash)
            source_hash = digest(source)
            ledger = {**status, "state": "owned_sdk_gamefeaturedata_created", "absent_before": True,
                      "source": str(source), "source_sha256": source_hash, "asset": OBJECT,
                      "asset_class": CLASS, "plugin_name": MOD, "actions_count": 0,
                      "primary_asset_types_to_scan_count": 0, "protected_inputs": request["pins"],
                      "intent_sha256": digest(intent_path), "namespace": namespace,
                      "original_creation_receipt_sha256": request["pins"]["creation"]["sha256"]}
            _write_new(ledger_path, ledger)
            _check_pins(request, request_path, request_hash)
            if digest(source) != source_hash:
                raise RuntimeError("New GameFeatureData package changed after ledger")
            status.update(state="sdk_gamefeaturedata_authored", asset=OBJECT, asset_class=CLASS,
                          source=str(source), source_sha256=source_hash, engine_version=engine,
                          ownership_ledger=str(ledger_path), ownership_ledger_sha256=digest(ledger_path),
                          protected_inputs=request["pins"], namespace=namespace)
        _check_pins(request, request_path, request_hash)
        _write_new(result_path, status)
        return status
    except Exception as exc:
        failure = {**status, "state": "gfd_authoring_failed", "error_type": type(exc).__name__,
                   "error": str(exc), "partial_new_package_may_remain": True,
                   "ownership_policy": "No cleanup/adoption/overwrite; retain intent and inspect owned paths."}
        if not result_path.exists():
            _write_new(result_path, failure)
        raise


if __name__ == "__main__":
    import unreal
    selected = os.environ.get("ZONEFPV_GFD_REQUEST")
    if not selected:
        raise RuntimeError("Explicit ZONEFPV_GFD_REQUEST is required")
    result = author(unreal, selected)
    unreal.log("ZoneFPV GameFeatureData: " + result["state"] + "; runtime/cook validation remains separate")
