"""Finite official cook5 driver. prepare is workspace-only; run launches once.

The official exact NewContent child alone replaces its backed-up owned outputs.
No manual deletion, skip-cook, retry, game launch or installation is performed.
"""
from pathlib import Path
import datetime
import importlib.util
import json
import re
import shutil
import subprocess
import sys

if not __debug__:
    raise RuntimeError("Normal Python required")

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OLD_DRIVER = ROOT / "build/rc3-game-feature-data/run_cook4_once.py"
OLD_DRIVER_SHA = "6b46c63e54ad7762efab8f088bae52da1d4a3ce720d1f24d62582a0a4b96fa91"
OLD_PLAN = ROOT / "build/rc3-game-feature-data/cook4-plan.json"
OLD_PLAN_SHA = "21c8e5ec1bf61401081e12eba5dcbf68a1805b3cc097c2d6e2c62d708c63fe82"
PLAN = HERE / "cook5-plan.json"
ATTEMPT = HERE / "cook5-attempt"
NAMES = ["ZoneFPVThermal", "Thermal/BP_ThermalRetentionHolder",
         "Thermal/M_PP_ThermalComposite", "Thermal/M_ThermalEncoder",
         "Thermal/M_PP_ThermalStencilComposite"]
BASE = "ZoneFPVThermalStalker2-Windows-NewContent"
PACKAGES = ["/ZoneFPVThermal/" + name for name in NAMES]


def guards():
    sys.dont_write_bytecode = True
    import hashlib
    if hashlib.sha256(OLD_DRIVER.read_bytes()).hexdigest() != OLD_DRIVER_SHA:
        raise RuntimeError("Reviewed old cook utility changed")
    spec = importlib.util.spec_from_file_location("cook5_reused_guards", OLD_DRIVER)
    driver = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(driver)
    mod = driver.load_author()
    if driver.sha(OLD_PLAN) != OLD_PLAN_SHA:
        raise RuntimeError("Reviewed old cook plan changed")
    return driver, mod, json.loads(OLD_PLAN.read_text(encoding="utf-8-sig"))


def pin(driver, mod, path):
    path = mod._path(Path(path), file=True)
    return {"path": str(path), "bytes": path.stat().st_size, "sha256": driver.sha(path)}


def verify(driver, mod, plan):
    if plan["driver_sha256"] != driver.sha(Path(__file__)):
        raise RuntimeError("Cook5 driver changed after preparation")
    if plan["source_package_names"] != PACKAGES or plan["expected_registry_records"] != 6:
        raise RuntimeError("Five-package cook contract changed")
    for row in plan["pins"]:
        if pin(driver, mod, row["path"]) != row:
            raise RuntimeError("Frozen cook5 source/evidence changed: " + row["path"])


def prepare(token):
    driver, mod, old = guards()
    driver.closed()
    driver.fixed(mod, old)
    if not re.fullmatch(r"[0-9a-f]{32}", token):
        raise RuntimeError("Exact fresh author token required")
    author_path = ROOT / "tools/thermal-material/Saved/thermal-authoring.json"
    build_path = ROOT / "tools/thermal-material/Saved/thermal-build.json"
    author = json.loads(author_path.read_text(encoding="utf-8-sig"))
    build = json.loads(build_path.read_text(encoding="utf-8-sig"))
    sdk_mod = driver.SDK / "Stalker2/Mods/ZoneFPVThermal"
    material = "/ZoneFPVThermal/Thermal/M_PP_ThermalStencilComposite.M_PP_ThermalStencilComposite"
    source = sdk_mod / "Content/Thermal/M_PP_ThermalStencilComposite.uasset"
    if (author.get("state") != "editor_asset_authored" or build.get("state") != "editor_asset_authored"
            or author.get("build_token") != token or build.get("build_token") != token
            or author.get("material") != material or build.get("material") != material
            or author.get("rendering_contract") != "component-stencil-temperature/1"
            or author.get("temperature_tags") != {"skin": 241, "clothing": 242, "gear": 243, "metal": 244}
            or not author.get("original_target_materials_unchanged")
            or not author.get("material_properties_readback_verified")
            or build.get("author_exit_code") != 0 or build.get("ue_cook_succeeded") is not False
            or author.get("project") != str(driver.SDK / "Stalker2/Stalker2.uproject")
            or Path(author.get("source_material", "")) != source
            or author.get("source_material_sha256") != driver.sha(source)
            or build.get("source_material_sha256") != driver.sha(source)):
        raise RuntimeError("Fresh successful stencil author/build receipt closure failed")
    sources = [sdk_mod / ("Content/" + name + ".uasset") for name in NAMES]
    actual = set((sdk_mod / "Content").rglob("*.uasset"))
    if actual != set(sources):
        raise RuntimeError("Unexpected owned source package set")
    before = json.loads((HERE / "SDK_SOURCE_BACKUP.json").read_text(encoding="utf-8-sig"))
    for row in before["files"]:
        if row["source"].endswith(".uasset") or row["source"].endswith(".uplugin"):
            if driver.sha(Path(row["source"])) != row["sha256"] or driver.sha(Path(row["backup"])) != row["sha256"]:
                raise RuntimeError("Original four source packages/descriptor changed")
    shader = ROOT / "tools/thermal-material/thermal_composite.hlsl"
    script = ROOT / "tools/thermal-material/author_material.py"
    build_script = ROOT / "tools/thermal-material/build_material.ps1"
    if (author["hlsl_sha256"] != driver.sha(shader) or author["author_script_sha256"] != driver.sha(script)
            or build["build_script_sha256"] != driver.sha(build_script)
            or build["author_log_sha256"] != driver.sha(Path(build["author_log"]))):
        raise RuntimeError("Actual author source/log lineage changed")
    ledger = Path(author["asset_ownership_ledger"])
    if "/ZoneFPVThermal/Thermal/M_PP_ThermalStencilComposite" not in json.loads(ledger.read_text(encoding="utf-8-sig"))["assets"]:
        raise RuntimeError("New source absent from actual SDK ownership ledger")
    paths = [Path(row["path"]) for row in old["fixed_input_hashes"]]
    paths += sources + [author_path, build_path, shader, script, build_script,
                        ledger, Path(build["author_log"]), HERE / "SDK_SOURCE_BACKUP.json", OLD_DRIVER, OLD_PLAN]
    pins = [pin(driver, mod, path) for path in sorted(set(paths))]
    roots = [driver.SDK / f"Stalker2/SavedMods/{kind}/ZoneFPVThermal/Windows/NewContent/Windows" for kind in ("Cooked", "Staged")]
    if roots != [Path(value) for value in old["exact_child_deletion_targets"]]:
        raise RuntimeError("Official owned child output roots changed")
    outputs = [{"sdk_root": str(path), "files": driver.inventory(mod, path)} for path in roots]
    responses = [pin(driver, mod, path) for path in old["backup_plan"]["additional_response_files"]]
    plan = {"schema": 1, "state": "cook5_prepared_not_launched", "driver_path": str(Path(__file__)), "driver_sha256": driver.sha(Path(__file__)),
            "author_token": token, "source_package_names": PACKAGES, "expected_registry_records": 6,
            "pins": pins, "current_bounded_owned_output_inventory": outputs,
            "response_files": responses, "exact_child_deletion_targets": [str(path) for path in roots],
            "command": old["controlled_command_not_executed"], "automatic_retry": False,
            "manual_delete": False, "installed": False}
    verify(driver, mod, plan)
    mod._write_new(PLAN, plan)
    print(json.dumps({"state": plan["state"], "plan": str(PLAN), "sha256": driver.sha(PLAN)}))


def run(expected_plan_sha):
    driver, mod, old = guards()
    if not re.fullmatch(r"[0-9a-f]{64}", expected_plan_sha) or driver.sha(PLAN) != expected_plan_sha:
        raise RuntimeError("Explicit reviewed plan hash required")
    plan = json.loads(PLAN.read_text(encoding="utf-8-sig"))
    verify(driver, mod, plan)
    driver.closed()
    driver.fixed(mod, old)
    if plan["command"] != old["controlled_command_not_executed"]:
        raise RuntimeError("Exact previously proven official child command changed")
    roots = [Path(path) for path in plan["exact_child_deletion_targets"]]
    if roots != [driver.SDK / f"Stalker2/SavedMods/{kind}/ZoneFPVThermal/Windows/NewContent/Windows" for kind in ("Cooked", "Staged")]:
        raise RuntimeError("Exact bounded child paths changed")
    mod._path(ATTEMPT, absent=True).mkdir(exist_ok=False)
    backup = ATTEMPT / "before-owned-sdk"
    rows = []
    for label, root, expected in zip(("Cooked", "Staged"), roots, plan["current_bounded_owned_output_inventory"]):
        if str(root) != expected["sdk_root"] or driver.inventory(mod, root) != expected["files"]:
            raise RuntimeError("Owned old SDK output changed before backup")
        for item in expected["files"]:
            source = mod._path(root / item["relative_path"], file=True)
            target = mod._path(backup / label / item["relative_path"], absent=True)
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, target)
            if driver.sha(source) != item["sha256"] or driver.sha(target) != item["sha256"]:
                raise RuntimeError("Owned output backup verification failed")
            rows.append({"source": str(source), "backup": str(target), **item})
        if driver.inventory(mod, root) != expected["files"]:
            raise RuntimeError("Owned SDK output changed during backup")
    for row in plan["response_files"]:
        if pin(driver, mod, row["path"]) != row:
            raise RuntimeError("Old response changed before backup")
        target = mod._path(backup / "ResponseFiles" / Path(row["path"]).name, absent=True)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(row["path"], target)
        if driver.sha(target) != row["sha256"] or pin(driver, mod, row["path"]) != row:
            raise RuntimeError("Response backup verification failed")
        rows.append({"source": row["path"], "backup": str(target), **row})
    verify(driver, mod, plan)
    if driver.sha(PLAN) != expected_plan_sha:
        raise RuntimeError("Reviewed plan changed during backup")
    mod._write_new(ATTEMPT / "BACKUP.json", {"state": "bounded_owned_sdk_backup_verified", "files": rows, "plan_sha256": expected_plan_sha})
    command = plan["command"]
    start = datetime.datetime.now(datetime.timezone.utc).isoformat()
    mod._write_new(ATTEMPT / "launch-intent.json", {"state": "official_cook5_intent", "plan_sha256": expected_plan_sha,
                    "driver_sha256": driver.sha(Path(__file__)), "started_utc": start, "command": command})
    verify(driver, mod, plan)
    if driver.sha(PLAN) != expected_plan_sha:
        raise RuntimeError("Reviewed plan changed before dispatch")
    driver.closed()
    command_line = subprocess.list2cmdline([command["program"], *command["args"]])
    print(json.dumps({"state": "starting_official_cook5_once", "attempt": str(ATTEMPT)}), flush=True)
    with (ATTEMPT / "stdout.log").open("xb") as stream:
        proc = subprocess.Popen(["cmd.exe", "/d", "/s", "/c", command_line], cwd=command["cwd"], stdin=subprocess.DEVNULL,
                                stdout=stream, stderr=subprocess.STDOUT, creationflags=subprocess.CREATE_NO_WINDOW)
        code = proc.wait()
    verify(driver, mod, plan)
    if driver.sha(PLAN) != expected_plan_sha:
        raise RuntimeError("Reviewed plan changed during official cook")
    result = {"state": "official_cook5_completed_requires_inventory_review", "author_token": plan["author_token"],
              "exit_code": code, "pid": proc.pid, "plan_sha256": expected_plan_sha, "started_utc": start,
              "ended_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(), "stdout_sha256": driver.sha(ATTEMPT / "stdout.log"),
              "backup_sha256": driver.sha(ATTEMPT / "BACKUP.json"), "protected_inputs_unchanged": True, "installed": False}
    mod._write_new(ATTEMPT / "COOK_RUN.json", result)
    print(json.dumps(result), flush=True)
    if code:
        raise RuntimeError("Official child cook failed; preserve evidence, no automatic retry")


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in ("prepare", "run"):
        raise RuntimeError("Explicit prepare AUTHOR_TOKEN or run REVIEWED_PLAN_SHA256 required")
    (prepare if sys.argv[1] == "prepare" else run)(sys.argv[2])
