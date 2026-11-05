"""One official SDK child cook for a newly owned fourth source asset.

Import is inert. This never installs into the game and never removes files
itself. The reviewed official pipeline replaces its exact owned child outputs.
"""
from pathlib import Path
import datetime
import hashlib
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import uuid

BUILD = Path(__file__).resolve().parent
ROOT = BUILD.parents[1]
SDK = Path("D:/EpicGames/STALKER2ZoneKit")
PLAN = BUILD / "cook4-plan.json"
PLAN_SHA = "21c8e5ec1bf61401081e12eba5dcbf68a1805b3cc097c2d6e2c62d708c63fe82"
AUTHOR_SHA = "bbebbcd29e19e7256c3adfa615ea5adddf36e60ae6581e3de0983a375463f5b6"


def sha(path):
    digest = hashlib.sha256()
    with path.open('rb') as stream:
        for chunk in iter(lambda: stream.read(1048576), b''):
            digest.update(chunk)
    return digest.hexdigest()


def load_author():
    path = ROOT / "tools/thermal-material/author_gfd.py"
    if sha(path) != AUTHOR_SHA:
        raise RuntimeError("Frozen author source changed")
    spec = importlib.util.spec_from_file_location("gfd_cook4_guard", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    mod._path(path, file=True)
    return mod


def closed():
    result = subprocess.run(["pwsh", "-NoProfile", "-Command",
        "$ErrorActionPreference='Stop';$busy=@(Get-Process | Where-Object { $_.ProcessName -like 'Stalker2*' -or $_.ProcessName -eq 'ZoneFPVInput' -or $_.ProcessName -like 'UnrealEditor*' -or $_.ProcessName -eq 'AutomationTool' -or $_.ProcessName -eq 'UnrealPak' });$uat=@(Get-CimInstance Win32_Process -Filter \"Name='dotnet.exe'\" | Where-Object { if($null -eq $_.CommandLine){throw 'Cannot establish dotnet command ownership'}; $_.CommandLine -match '(?i)AutomationTool[.]dll' });if($busy.Count -or $uat.Count){$busy|Select-Object ProcessName,Id|ConvertTo-Json -Compress;$uat|Select-Object Name,ProcessId|ConvertTo-Json -Compress;exit 7}"],
        capture_output=True, text=True, timeout=20)
    if result.returncode:
        raise RuntimeError("Game/helper/editor/cook closed gate failed: " + result.stdout + result.stderr)


def inventory(mod, directory):
    mod._path(directory)
    if not directory.is_dir():
        raise RuntimeError("Missing exact owned output directory")
    result, total = [], 0
    def onerror(error):
        raise error
    for base, directories, files in os.walk(directory, followlinks=False, onerror=onerror):
        for name in directories:
            mod._path(Path(base) / name)
        for name in files:
            path = mod._path(Path(base) / name, file=True)
            size = path.stat().st_size
            if len(result) >= 64 or size > 33554432 - total:
                raise RuntimeError("Unexpected output inventory exceeds finite backup limit")
            total += size
            result.append({"relative_path": path.relative_to(directory).as_posix(),
                "bytes": size, "sha256": sha(path)})
    return sorted(result, key=lambda row: row["relative_path"])


def fixed(mod, plan):
    for row in plan["fixed_input_hashes"]:
        path = mod._path(Path(row["path"]), file=True)
        if path.stat().st_size != row["bytes"] or sha(path) != row["sha256"]:
            raise RuntimeError("Frozen SDK input changed: " + str(path))


def owned_source(mod, token):
    if not re.fullmatch(r"[0-9a-f]{32}", token):
        raise RuntimeError("Explicit successful author token required")
    attempt = BUILD / ("attempt-" + token)
    result, _ = mod._json(attempt / "result.json")
    run, _ = mod._json(attempt / "SDK_RUN.json")
    ledger, ledger_hash = mod._json(attempt / "ownership.json")
    request, request_hash = mod._json(attempt / "request.json")
    launch, _ = mod._json(attempt / "launch-intent.json")
    intent, intent_hash = mod._json(attempt / "intent.json")
    expected_source = mod.PROJECT.parent / "Mods/ZoneFPVThermal/Content/ZoneFPVThermal.uasset"
    if (result.get("state") != "sdk_gamefeaturedata_authored" or result.get("token") != token
            or result.get("mode") != "AuthorOnly" or run.get("exit_code") != 0
            or run.get("result_sha256") != sha(attempt / "result.json")
            or run.get("token") != token or run.get("mode") != "AuthorOnly"
            or ledger.get("state") != "owned_sdk_gamefeaturedata_created"
            or ledger.get("token") != token or ledger.get("absent_before") is not True
            or ledger.get("asset") != mod.OBJECT or ledger.get("asset_class") != mod.CLASS
            or ledger.get("plugin_name") != mod.MOD or ledger.get("actions_count") != 0
            or ledger.get("primary_asset_types_to_scan_count") != 0
            or Path(ledger.get("source", "")) != expected_source
            or ledger.get("source_sha256") != sha(mod._path(expected_source, file=True))
            or result.get("source_sha256") != ledger["source_sha256"]
            or result.get("ownership_ledger_sha256") != ledger_hash
            or result.get("request_sha256") != request_hash or launch.get("request_sha256") != request_hash
            or intent.get("request_sha256") != request_hash or ledger.get("intent_sha256") != intent_hash):
        raise RuntimeError("Fresh actual SDK ownership closure failed")
    mod._check_pins(request, attempt / "request.json", request_hash)
    proof = {name: {"path": str(attempt / name), "sha256": sha(attempt / name)}
        for name in ("request.json", "launch-intent.json", "intent.json", "result.json", "ownership.json", "SDK_RUN.json", "editor.log", "stdout.log")}
    # The official cook intentionally replaces its prior cooked/staged outputs.
    # Preserve all source inputs and archived cook3 copies; exclude only the
    # explicitly declared mutable old SDK output records from post-cook pins.
    protected = {name: pin for name, pin in request["pins"].items() if not name.startswith("cook3-sdk::")}
    protected["new_gfd"] = {"path": str(expected_source), "sha256": ledger["source_sha256"]}
    return {**proof, **protected}


def verify_pins(mod, pins):
    for pin in pins.values():
        path = mod._path(Path(pin["path"]), file=True)
        if sha(path) != pin["sha256"]:
            raise RuntimeError("Protected source/evidence changed: " + str(path))


def main():
    sys.dont_write_bytecode = True
    if len(sys.argv) != 2:
        raise RuntimeError("Exactly one successful AuthorOnly token required")
    mod = load_author()
    mod._path(PLAN, file=True)
    if sha(PLAN) != PLAN_SHA:
        raise RuntimeError("Reviewed cook4 plan changed")
    plan, _ = mod._json(PLAN)
    closed()
    fixed(mod, plan)
    pins = owned_source(mod, sys.argv[1])
    expected_roots = [SDK / f"Stalker2/SavedMods/{kind}/ZoneFPVThermal/Windows/NewContent/Windows" for kind in ("Cooked", "Staged")]
    if [Path(value) for value in plan["exact_child_deletion_targets"]] != expected_roots:
        raise RuntimeError("Exact official deletion targets changed")
    for row, directory in zip(plan["current_bounded_owned_output_inventory"], expected_roots):
        if Path(row["sdk_root"]) != directory or inventory(mod, directory) != sorted(row["files"], key=lambda item: item["relative_path"]):
            raise RuntimeError("Old owned SDK output inventory changed before backup")
    attempt = mod._path(BUILD / ("cook4-" + uuid.uuid4().hex), absent=True)
    attempt.mkdir(exist_ok=False)
    backup = attempt / "before-owned-sdk"
    backup.mkdir(exist_ok=False)
    rows = []
    for kind, directory in zip(("Cooked", "Staged"), expected_roots):
        for item in inventory(mod, directory):
            source = mod._path(directory / item["relative_path"], file=True)
            target = mod._path(backup / kind / item["relative_path"], absent=True)
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, target)
            if sha(source) != item["sha256"] or sha(target) != item["sha256"]:
                raise RuntimeError("Owned output backup verification failed")
            rows.append({"source": str(source), "backup": str(target), **item})
    for source_name in plan["backup_plan"]["additional_response_files"]:
        source = mod._path(Path(source_name), file=True)
        target = mod._path(backup / "ResponseFiles" / source.name, absent=True)
        target.parent.mkdir(parents=True, exist_ok=True)
        digest = sha(source)
        shutil.copy2(source, target)
        if sha(source) != digest or sha(target) != digest:
            raise RuntimeError("Response file backup verification failed")
        rows.append({"source": str(source), "backup": str(target), "bytes": source.stat().st_size, "sha256": digest})
    for row, directory in zip(plan["current_bounded_owned_output_inventory"], expected_roots):
        if inventory(mod, directory) != sorted(row["files"], key=lambda item: item["relative_path"]):
            raise RuntimeError("Owned output changed during verified backup")
    verify_pins(mod, pins)
    mod._write_new(attempt / "BACKUP.json", {"state": "owned_sdk_backup_verified", "files": rows, "protected": pins, "plan_sha256": PLAN_SHA})
    cmd = plan["controlled_command_not_executed"]
    old, _ = mod._json(ROOT / "build/rc3-night/official-cook3/official-cook.json")
    if cmd["args"] != old["command"] or Path(cmd["program"]) != SDK / "Engine/Build/BatchFiles/RunUAT.bat" or Path(cmd["cwd"]) != SDK:
        raise RuntimeError("Cook4 command differs from previously verified official child")
    command_line = subprocess.list2cmdline([cmd["program"], *cmd["args"]])
    started = datetime.datetime.now(datetime.timezone.utc).isoformat()
    mod._write_new(attempt / "launch-intent.json", {"state": "official_cook4_intent", "started_utc": started,
        "author_token": sys.argv[1], "program": cmd["program"], "args": cmd["args"], "exact_child_deletion_targets": [str(path) for path in expected_roots],
        "backup_sha256": sha(attempt / "BACKUP.json"), "protected": pins, "game_launched": False, "installed": False})
    fixed(mod, plan)
    verify_pins(mod, pins)
    closed()
    print(json.dumps({"state": "starting_official_cook4", "attempt": str(attempt)}), flush=True)
    with (attempt / "stdout.log").open("xb") as stream:
        proc = subprocess.Popen(["cmd.exe", "/d", "/s", "/c", command_line], cwd=str(SDK),
            stdin=subprocess.DEVNULL, stdout=stream, stderr=subprocess.STDOUT, creationflags=subprocess.CREATE_NO_WINDOW)
        # No automatic termination/retry: if the external tool stalls, root
        # inspects the exact owned process tree before deciding next action.
        code = proc.wait()
    verify_pins(mod, pins)
    fixed(mod, plan)
    result = {"state": "official_cook4_completed_requires_inventory_review", "exit_code": code,
        "author_token": sys.argv[1], "started_utc": started, "ended_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "pid": proc.pid, "stdout_sha256": sha(attempt / "stdout.log"), "backup_sha256": sha(attempt / "BACKUP.json"),
        "protected_inputs_unchanged": True, "game_launched": False, "installed": False}
    mod._write_new(attempt / "COOK_RUN.json", result)
    print(json.dumps({**result, "attempt": str(attempt)}), flush=True)
    if code:
        raise RuntimeError("Official SDK cook4 failed; preserve outputs/logs, no automatic retry")


if __name__ == "__main__":
    main()
