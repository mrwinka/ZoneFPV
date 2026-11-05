"""SDK-only Slate tick host, entered by a nonce-guarded init_unreal.py.

No Python CLI auto-exit mode is used. The probe's real positive and negative
controls decide its result; this host records observed ticks and quits its SDK.
The launcher must also enforce an external deadline if no tick ever arrives.
"""
from pathlib import Path
import hashlib
import importlib.util
import json
import os
import time
import traceback

import unreal


ROOT = Path(__file__).resolve().parent
PROBE_PATH = ROOT / "probe_holder_gc.py"
PROBE_HASH = "f44655cd117c317dee721a0d04460926bd7af9d3f492b4bbc03a235465bb2076"
HOST_STATUS = ROOT / "Saved/thermal-holder-gc-host.json"
_handle = None
_generator = None
_busy = False
_finished = False
_started = 0.0
_initial_probe_hash = None
_observed_probe_token = None
_state = {"schema": 1, "state": "initializing", "ticks": 0, "next_calls": 0,
          "launcher_token": os.environ.get("ZONEFPV_THERMAL_BUILD_TOKEN"),
          "sdk_only": True, "game_launched": False,
          "native_root_unroot_tested": False, "runtime_gc_retention_verified": False}


def save():
    HOST_STATUS.parent.mkdir(parents=True, exist_ok=True)
    HOST_STATUS.write_text(json.dumps(_state, indent=2) + "\n", encoding="utf-8")


def finish(state, error=None):
    global _handle, _generator, _finished
    if _finished:
        return
    _finished = True
    handle, generator = _handle, _generator
    _handle, _generator = None, None
    _state["state"] = state
    _state["elapsed_seconds"] = time.monotonic() - _started
    if error is not None:
        _state["error"] = error
    cleanup_errors = []
    try:
        try:
            if handle is not None:
                unreal.unregister_slate_post_tick_callback(handle)
        except Exception:
            cleanup_errors.append("unregister: " + traceback.format_exc())
        try:
            if generator is not None:
                generator.close()  # Clears only the probe's transient cells.
        except Exception:
            cleanup_errors.append("close: " + traceback.format_exc())
        try:
            receipt = ROOT / "Saved/thermal-holder-gc-probe.json"
            _state["probe_receipt_fresh"] = False
            if receipt.is_file():
                content = receipt.read_bytes()
                result = json.loads(content.decode("utf-8-sig"))
                receipt_hash = hashlib.sha256(content).hexdigest()
                fresh = (_state["next_calls"] > 0 and receipt_hash != _initial_probe_hash
                         and result.get("probe_script_sha256") == PROBE_HASH
                         and isinstance(result.get("token"), str)
                         and (not _observed_probe_token or result["token"] == _observed_probe_token))
                _state["probe_receipt_fresh"] = fresh
                if fresh:
                    _state["probe_receipt_sha256"] = receipt_hash
                    _state["probe_state"] = result.get("state")
                    _state["probe_token"] = result.get("token")
        except Exception:
            cleanup_errors.append("receipt: " + traceback.format_exc())
        if cleanup_errors:
            _state["state"] = "host_cleanup_failed"
            _state["cleanup_errors"] = cleanup_errors
        save()
    finally:
        # Always attempt to quit our verified SDK, even after cleanup failures.
        unreal.SystemLibrary.quit_editor()


def tick(_delta_seconds):
    global _busy, _observed_probe_token
    if _busy or _finished:
        return
    _busy = True
    try:
        _state["ticks"] += 1
        if time.monotonic() - _started > 30 or _state["ticks"] > 40:
            finish("inconclusive_host_tick_deadline")
            return
        try:
            _state["next_calls"] += 1
            value = next(_generator)
            if value is not None:
                raise RuntimeError("Unexpected probe yield; refusing to reinterpret it")
            _state["state"] = "editor_tick_observed_probe_pending"
            receipt = ROOT / "Saved/thermal-holder-gc-probe.json"
            result = json.loads(receipt.read_text(encoding="utf-8-sig"))
            if result.get("probe_script_sha256") != PROBE_HASH or not result.get("token"):
                raise RuntimeError("Probe did not write its current token/source receipt")
            if _observed_probe_token and result["token"] != _observed_probe_token:
                raise RuntimeError("Probe receipt token changed between editor ticks")
            _observed_probe_token = result["token"]
            save()
        except StopIteration:
            finish("probe_generator_completed_requires_control_receipt")
    except Exception:
        finish("host_failed", traceback.format_exc())
    finally:
        _busy = False


def start():
    global _handle, _generator, _started, _initial_probe_hash
    _started = time.monotonic()
    receipt = ROOT / "Saved/thermal-holder-gc-probe.json"
    if receipt.is_file():
        _initial_probe_hash = hashlib.sha256(receipt.read_bytes()).hexdigest()
    for name in ("register_slate_post_tick_callback", "unregister_slate_post_tick_callback"):
        if not callable(getattr(unreal, name, None)):
            raise RuntimeError("Documented SDK Slate tick API unavailable: " + name)
    if not callable(getattr(unreal.SystemLibrary, "quit_editor", None)):
        raise RuntimeError("Documented SDK quit_editor API unavailable")
    if hashlib.sha256(PROBE_PATH.read_bytes()).hexdigest() != PROBE_HASH:
        raise RuntimeError("GC probe changed after review")
    spec = importlib.util.spec_from_file_location("zonefpv_sdk_gc_probe", PROBE_PATH)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    _generator = module.probe_steps()
    _handle = unreal.register_slate_post_tick_callback(tick)
    _state["state"] = "registered_waiting_for_real_editor_tick"
    _state["probe_script_sha256"] = PROBE_HASH
    _state["wrapper_sha256"] = hashlib.sha256(Path(__file__).read_bytes()).hexdigest()
    save()


try:
    start()
except Exception:
    finish("host_setup_failed", traceback.format_exc())
    raise
