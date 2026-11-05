"""Read-only ownership/mount preflight for the official thermal content mod.

Receipts are explicit trusted inputs, not signatures or proof of engine safety.
Call inside the selected SDK Python session before authoring. No Unreal import,
plugin activation, directory creation, adoption or asset write happens here.
Mock tests prove guards only; target mount/load still requires actual readbacks.
UE5.5 API: PluginBlueprintLibrary and Paths (official Python API reference).
"""
from pathlib import Path
import hashlib
import json
import re


class NamespaceError(RuntimeError):
    """The owned mod or the exact current editor namespace was not proved."""


def _error(message):
    raise NamespaceError(message)


def _absolute(value, label, *, exists=True, directory=False):
    if isinstance(value, Path):
        value = str(value)
    if not isinstance(value, str) or not value or "\0" in value:
        _error(f"Invalid {label} path")
    path = Path(value)
    if not path.is_absolute() or ".." in path.parts:
        _error(f"Explicit absolute {label} path required")
    try:
        resolved = path.resolve(strict=exists)
        if exists and not (resolved.is_dir() if directory else resolved.is_file()):
            _error(f"Missing {label}")
    except (OSError, ValueError, RuntimeError) as exc:
        if isinstance(exc, NamespaceError):
            raise
        raise NamespaceError(f"Cannot resolve {label}") from exc
    return resolved


def _hash(path, limit=None):
    result = hashlib.sha256()
    size = 0
    try:
        with path.open("rb") as stream:
            for chunk in iter(lambda: stream.read(65536), b""):
                size += len(chunk)
                if limit is not None and size > limit:
                    _error("Oversized ownership evidence")
                result.update(chunk)
    except OSError as exc:
        raise NamespaceError("Cannot hash ownership evidence") from exc
    return result.hexdigest()


def _json(path, label):
    def unique(pairs):
        value = {}
        for key, item in pairs:
            if key in value:
                _error(f"Duplicate field in {label}")
            value[key] = item
        return value
    try:
        if path.stat().st_size > 262144:
            _error(f"Oversized {label}")
        with path.open("rb") as stream:
            data = stream.read(262145)
        if len(data) > 262144:
            _error(f"Oversized {label}")
        value = json.loads(data.decode("utf-8-sig"), object_pairs_hook=unique)
    except (OSError, UnicodeError, ValueError) as exc:
        raise NamespaceError(f"Cannot read {label}") from exc
    if not isinstance(value, dict):
        _error(f"Invalid {label}")
    # Bind semantics and digest to the same immutable bytes, not two reads.
    return value, hashlib.sha256(data).hexdigest()


def _expected(path, label, *, directory=False):
    """Reject a symlink/junction redirect inside the chosen project/mod path."""
    resolved = _absolute(str(path), label, directory=directory)
    if resolved != path:
        _error(f"Redirected {label}")
    return resolved


def _digest(value, label):
    if not isinstance(value, str) or not re.fullmatch(r"[0-9a-fA-F]{64}", value):
        _error(f"Invalid {label} SHA256")
    return value.lower()


def validate_owned_mod(unreal, receipt_path, project_path, mod_name="ZoneFPVThermal"):
    """Return canonical content_dir/mount_root after exact receipt + SDK proof.

    An official_mod_created receipt must bind project, Mods root, descriptor,
    descriptor SHA256 and successful creation log. Missing APIs fail closed.
    Two consistent read-only editor snapshots precede a final evidence recheck.
    This is an authoring preflight snapshot, not a persistent runtime lease.
    """
    if not isinstance(mod_name, str) or not re.fullmatch(r"[A-Za-z][A-Za-z0-9_]{0,63}", mod_name):
        _error("Invalid explicit mod name")
    # A basename that Windows treats as a device cannot become an owned mod.
    if re.fullmatch(r"(?i:CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])", mod_name):
        _error("Reserved mod name")
    receipt_file = _absolute(receipt_path, "receipt")
    project = _absolute(project_path, "project")
    if project.suffix.lower() != ".uproject":
        _error("Expected an explicit uproject")
    project_dir = project.parent
    mods = _expected(project_dir / "Mods", "project Mods root", directory=True)
    mod_root = _expected(mods / mod_name, "owned mod root", directory=True)
    descriptor = _expected(mod_root / (mod_name + ".uplugin"), "owned descriptor")
    content = _expected(mod_root / "Content", "owned Content root", directory=True)
    receipt, receipt_before = _json(receipt_file, "creation receipt")
    if (type(receipt.get("schema")) is not int or receipt["schema"] != 1
            or receipt.get("state") != "official_mod_created"
            or receipt.get("creator") != "GSCCreatePlainMod"
            or receipt.get("absent_before") is not True
            or type(receipt.get("exit_code")) is not int or receipt["exit_code"] != 0
            or receipt.get("mod_name") != mod_name):
        _error("Unconfirmed official mod creation receipt")
    for key, expected, directory in (("project", project, False), ("path", mod_root, True),
                                     ("descriptor", descriptor, False)):
        if _absolute(receipt.get(key), "receipt " + key, directory=directory) != expected:
            _error("Receipt ownership path mismatch: " + key)
    descriptor_hash = _digest(receipt.get("descriptor_sha256"), "descriptor")
    log = _absolute(receipt.get("creation_log"), "creation log")
    log_hash = _digest(receipt.get("creation_log_sha256"), "creation log")
    metadata, metadata_hash = _json(descriptor, "owned descriptor")
    if metadata_hash != descriptor_hash or _hash(log) != log_hash:
        _error("Creation evidence hash mismatch")
    if metadata.get("CanContainContent") is not True or metadata.get("FriendlyName") != mod_name:
        _error("Unexpected official content-mod descriptor")

    paths = getattr(unreal, "Paths", None)
    plugins = getattr(unreal, "PluginBlueprintLibrary", None)
    path_methods = ("get_project_file_path", "project_dir", "project_mods_dir", "convert_relative_path_to_full")
    plugin_methods = ("get_plugin_descriptor_file_path", "get_plugin_content_dir",
                      "get_plugin_mounted_asset_path", "is_plugin_mounted", "get_enabled_plugin_names")
    if any(not callable(getattr(paths, key, None)) for key in path_methods) or any(
            not callable(getattr(plugins, key, None)) for key in plugin_methods):
        _error("Required SDK namespace query API unavailable")

    def engine_path(value, label, *, directory=False):
        if not isinstance(value, str) or not value:
            _error("Missing SDK " + label)
        converted = paths.convert_relative_path_to_full(value)
        return _absolute(converted, "SDK " + label, directory=directory)

    def snapshot():
        try:
            actual_project = engine_path(paths.get_project_file_path(), "project")
            actual_project_dir = engine_path(paths.project_dir(), "project root", directory=True)
            actual_mods = engine_path(paths.project_mods_dir(), "Mods root", directory=True)
            actual_descriptor = engine_path(plugins.get_plugin_descriptor_file_path(mod_name), "descriptor")
            actual_content = engine_path(plugins.get_plugin_content_dir(mod_name), "Content root", directory=True)
            mount = plugins.get_plugin_mounted_asset_path(mod_name)
            mounted = plugins.is_plugin_mounted(mod_name)
            enabled = plugins.get_enabled_plugin_names()
            if isinstance(enabled, (str, bytes)) or enabled is None:
                _error("Invalid enabled-plugin query")
            # Unreal arrays are finite; bound an unexpected injected iterable too.
            names = []
            for name in enabled:
                if type(name) is not str:
                    _error("Invalid enabled-plugin name")
                names.append(name)
                if len(names) > 4096:
                    _error("Oversized enabled-plugin query")
        except NamespaceError:
            raise
        except Exception as exc:
            raise NamespaceError("SDK namespace readback failed") from exc
        if (actual_project != project or actual_project_dir != project_dir or actual_mods != mods
                or actual_descriptor != descriptor or actual_content != content):
            _error("SDK ownership path mismatch")
        if mounted is not True or mod_name not in names:
            _error("Owned mod is not enabled and mounted")
        if not isinstance(mount, str) or mount not in ("/" + mod_name, "/" + mod_name + "/"):
            _error("Unexpected owned virtual mount")
        return (actual_project, actual_project_dir, actual_mods, actual_descriptor, actual_content, mount.rstrip("/"))

    first = snapshot()
    if snapshot() != first:
        _error("SDK namespace changed during preflight")
    # Callbacks can change files. Never return stale ownership after readbacks.
    for path, label, directory in ((mods, "project Mods root", True), (mod_root, "owned mod root", True),
                                    (descriptor, "owned descriptor", False), (content, "owned Content root", True)):
        _expected(path, label, directory=directory)
    if (_hash(receipt_file, 262144) != receipt_before or _hash(descriptor, 262144) != descriptor_hash or _hash(log) != log_hash):
        _error("Ownership evidence changed during preflight")
    return {"project": str(project), "mod_root": str(mod_root), "descriptor": str(descriptor),
            "descriptor_sha256": descriptor_hash, "content_dir": str(content), "mount_root": first[-1],
            "receipt_sha256": receipt_before, "sdk_namespace_readback_verified": True,
            "cooked_game_mount_verified": False}
