"""One reviewed official GSC child through an owned pinned NullRHI forwarder.

prepare only freezes workspace evidence. run requires its exact reviewed plan
hash. Failed normal cook5 and all its backups remain untouched. No auto retry.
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
CMD = Path("C:/Windows/System32/cmd.exe")  # Read-only provenance, never the job root.
PWSH = Path("C:/Users/blowfish/.cache/codex-runtimes/codex-primary-runtime/dependencies/native/powershell/pwsh.exe")
COOK_SCRIPT = HERE / "cook-v2/Invoke-OfficialCook.ps1"
DEADLINE_SECONDS = 1800

def official_script(command):
    def literal(value):
        if not isinstance(value, str) or any(char in value for char in "\r\n\0"):
            raise RuntimeError("Single-line exact official arguments required")
        return "'" + value.replace("'", "''") + "'"
    arguments = ",\n    ".join(literal(value) for value in command["args"])
    return ("$ErrorActionPreference = 'Stop'\n$fixedArguments = @(\n    " + arguments + "\n)\n& "
            + literal(command["program"]) + " @fixedArguments\n$childExitCode = $LASTEXITCODE\n"
            + "if ($null -eq $childExitCode) { throw 'Official child exit code unavailable' }\nexit $childExitCode\n")

def owned_job():
    spec = importlib.util.spec_from_file_location("visible_hair_cook_owned_job", HERE / "owned_sdk_job.py")
    module = importlib.util.module_from_spec(spec); spec.loader.exec_module(module)
    return module
PRIOR_DRIVER = ROOT / "build/rc3-stencil-render-bundle/run_cook5_once.py"
PRIOR_DRIVER_SHA = "003e5316841d6474e63f1fda99d3dc92940535737702750452739cddcea025b8"
PRIOR_PLAN = ROOT / "build/rc3-signed-depth-diagnostic/cook5-headless-plan.json"
PRIOR_PLAN_SHA = "7b0bde7c7add681e8adfb0a43737437db0b295e141e19bb5642899d4075c0e66"
PRIOR_RUN = ROOT / "build/rc3-signed-depth-diagnostic/cook5-headless-attempt/COOK_RUN.json"
PRIOR_RUN_SHA = "2d316b53549ebf850cbdf02cb9919fd88bfbfe8f7dec5a4a0b9d5b41691d9a04"
PLAN = HERE / "cook5-headless-plan-v2.json"
ATTEMPT = HERE / "cook-v2/cook5-headless-attempt"
LAUNCHER = HERE / "cook-v2/ZoneFPVHeadlessCooker.exe"
RECEIPT = ATTEMPT / "launcher-receipt.json"
BASE = "ZoneFPVThermalStalker2-Windows-NewContent"
NAMES = ["ZoneFPVThermal", "Thermal/BP_ThermalRetentionHolder", "Thermal/M_PP_ThermalComposite",
         "Thermal/M_ThermalEncoder", "Thermal/M_PP_ThermalStencilComposite"]
PACKAGES = ["/ZoneFPVThermal/" + name for name in NAMES]


def load_prior():
    import hashlib
    sys.dont_write_bytecode = True
    if hashlib.sha256(PRIOR_DRIVER.read_bytes()).hexdigest() != PRIOR_DRIVER_SHA:
        raise RuntimeError("Frozen normal cook driver changed")
    spec = importlib.util.spec_from_file_location("headless_cook_prior_guards", PRIOR_DRIVER)
    prior = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(prior)
    return prior


def guards():
    return load_prior().guards()


def prior_plan(driver, mod):
    # The successful old command is historical evidence only. Its old shader,
    # PP asset, author receipt and source pins are intentionally not current.
    if driver.sha(PRIOR_PLAN) != PRIOR_PLAN_SHA or driver.sha(PRIOR_RUN) != PRIOR_RUN_SHA:
        raise RuntimeError("Last successful headless command/receipt changed")
    old = json.loads(PRIOR_PLAN.read_text(encoding="utf-8-sig"))
    run = json.loads(PRIOR_RUN.read_text(encoding="utf-8-sig"))
    if run["exit_code"] != 0 or run["headless"] is not True or run["plan_sha256"] != PRIOR_PLAN_SHA:
        raise RuntimeError("Expected actual successful previous cook")
    return old


def author_closure(driver, mod, token):
    if not re.fullmatch(r"[0-9a-f]{32}", token):
        raise RuntimeError("Fresh successful AuthorOnly token required")
    author_path = ROOT / "tools/thermal-material/Saved/thermal-authoring.json"
    build_path = ROOT / "tools/thermal-material/Saved/thermal-build.json"
    author = json.loads(author_path.read_text(encoding="utf-8-sig"))
    build = json.loads(build_path.read_text(encoding="utf-8-sig"))
    sdk_mod = driver.SDK / "Stalker2/Mods/ZoneFPVThermal"
    pp = sdk_mod / "Content/Thermal/M_PP_ThermalStencilComposite.uasset"
    obj = "/ZoneFPVThermal/Thermal/M_PP_ThermalStencilComposite.M_PP_ThermalStencilComposite"
    if (author.get("state") != "editor_asset_authored" or build.get("state") != "editor_asset_authored"
            or author.get("build_token") != token or build.get("build_token") != token
            or author.get("material") != obj or build.get("material") != obj
            or author.get("rendering_contract") != "original-material-temperature/6"
            or author.get("temperature_tags") != {"skin":241,"clothing":242,"gear":243,"metal":244}
            or author.get("original_target_materials_unchanged") is not True
            or author.get("material_properties_readback_verified") is not True
            or build.get("author_exit_code") != 0 or build.get("ue_cook_succeeded") is not False
            or Path(author.get("source_material", "")) != pp
            or author.get("source_material_sha256") != driver.sha(pp)
            or build.get("source_material_sha256") != driver.sha(pp)):
        raise RuntimeError("Actual new author/build/source closure failed")
    baseline_path = ROOT / "build/rc3-thermal-coverage/LOCAL_INSTALL.json"
    owner_path = ROOT / "build/rc3-signed-depth-diagnostic/ASSET_OWNER_INSTALL.json"
    if driver.sha(baseline_path) != "e7f1e2fe32ccd68cb2fc26f909e54d97b3e49d5ec26232e98a5614b0f1bc3210" or driver.sha(owner_path) != "409ad105da2a7d75aa82ac89adebcea79c2a2e404231c46ce7b38bebec3138a5":
        raise RuntimeError("Current runtime/asset-owner receipt changed")
    baseline = json.loads(baseline_path.read_text(encoding="utf-8-sig"))
    owner = json.loads(owner_path.read_text(encoding="utf-8-sig"))
    if (baseline.get("state") != "thermal_coverage_runtime_installed_unverified_in_game"
            or baseline.get("asset_owner_receipt_sha256") != "409ad105da2a7d75aa82ac89adebcea79c2a2e404231c46ce7b38bebec3138a5"
            or baseline.get("mount_binding") != owner.get("mount_binding")
            or baseline.get("assets") != owner.get("assets")):
        raise RuntimeError("Current runtime/asset-owner lineage changed")
    sources = [sdk_mod / ("Content/" + name + ".uasset") for name in NAMES]
    if set((sdk_mod / "Content").rglob("*.uasset")) != set(sources):
        raise RuntimeError("Exactly existing five source packages required; no new asset path")
    before_path = HERE / "SDK_SOURCE_BACKUP.json"
    before = json.loads(before_path.read_text(encoding="utf-8-sig"))
    if before["state"] != "verified_five_source_backup_before_visible_hair_author" or before["baseline_sha256"] != "7b48a5e6222e0c2e51f6febeb334642f9c08afaa195fa430738af3a43111d884" or before.get("asset_owner_sha256") != "409ad105da2a7d75aa82ac89adebcea79c2a2e404231c46ce7b38bebec3138a5":
        raise RuntimeError("Fresh current five-source backup required")
    old_pp = None
    for row in before["files"]:
        source, saved = Path(row["source"]), Path(row["backup"])
        mod._path(source, file=True);mod._path(saved, file=True)
        if driver.sha(saved) != row["sha256"]:
            raise RuntimeError("Source backup changed")
        if source == pp:
            old_pp = row["sha256"]
        elif source.suffix in (".uasset", ".uplugin") and driver.sha(source) != row["sha256"]:
            raise RuntimeError("Other four assets/descriptor changed during authoring")
    if old_pp is None or driver.sha(pp) == old_pp:
        raise RuntimeError("New stencil PP must be actually reauthored, not a stale receipt")
    shader = ROOT / "tools/thermal-material/thermal_composite.hlsl"
    script = HERE / "author_material_visible_hair.py"
    build_script = HERE / "build_visible_hair.ps1"
    log = Path(build["author_log"])
    if (author["hlsl_sha256"] != driver.sha(shader) or author["author_script_sha256"] != driver.sha(script)
            or build["build_script_sha256"] != driver.sha(build_script)
            or build["author_log_sha256"] != driver.sha(log)):
        raise RuntimeError("New author source/log bytes changed")
    actual = author.get("visible_hair_graph_readback", {})
    authored_run = json.loads((HERE / "author-attempt/AUTHOR_RUN.json").read_text(encoding="utf-8-sig"))
    if (author["hlsl_sha256"] != "df494ab94a940fda2319803b763899d7339a7f4f6c6352c3898b30eff7bfe279"
            or actual.get("code_normalized_utf8_sha256") != "26fc44b80d2a43163b9c2f1fe104394365e8ba850e509bf5417ca28fd899c1a4"
            or actual.get("scene_textures_actual") != author.get("scene_textures")
            or actual.get("all_scene_textures_unfiltered") is not True
            or authored_run.get("state") != "visible_hair_source_authored_not_cooked"
            or authored_run.get("build_token") != token or authored_run.get("native_expression_readback") != actual
            or authored_run.get("source_material_sha256") != driver.sha(pp)):
        raise RuntimeError("Fresh bounded visible-hair author/readback closure required")
    ledger = Path(author["asset_ownership_ledger"])
    if ledger != driver.SDK / "Stalker2/Saved/ZoneFPVThermal/asset-ownership.json" or "/ZoneFPVThermal/Thermal/M_PP_ThermalStencilComposite" not in json.loads(ledger.read_text(encoding="utf-8-sig"))["assets"]:
        raise RuntimeError("Owned existing PP ledger required")
    return sources + [Path(row["backup"]) for row in before["files"]] + [
        author_path, build_path, shader, script, build_script, ledger, log, before_path,
        HERE / "backup_sdk_sources.py", ROOT / "build/rc3-thermal-coverage/LOCAL_INSTALL.json", ROOT / "build/rc3-signed-depth-diagnostic/ASSET_OWNER_INSTALL.json"]


def verify(driver, mod, plan):
    old = prior_plan(driver, mod)
    if plan.get("deadline_seconds") != DEADLINE_SECONDS or plan.get("job_wrapper_sha256") != driver.sha(HERE / "owned_sdk_job.py") or plan.get("cmd_sha256") != driver.sha(CMD):
        raise RuntimeError("Frozen owned-job/deadline/command host changed")
    if plan.get("root_executable_sha256") != driver.sha(PWSH) or COOK_SCRIPT.read_text(encoding="utf-8") != official_script(plan["command"]):
        raise RuntimeError("Frozen exact PowerShell official-command host changed")
    if (plan["driver_sha256"] != driver.sha(Path(__file__)) or plan["source_package_names"] != PACKAGES
            or plan["expected_registry_records"] != 6 or plan["headless"] is not True
            or plan["author_token"] == old["author_token"] or Path(plan["launcher_receipt_path"]) != RECEIPT):
        raise RuntimeError("New headless source/driver contract changed")
    author_closure(driver, mod, plan["author_token"])
    for row in plan["pins"]:
        if load_prior().pin(driver, mod, row["path"]) != row:
            raise RuntimeError("Frozen visible-hair input changed: " + row["path"])
    expected = dict(old["command"])
    expected["args"] = ["-UnrealExe=" + str(LAUNCHER).replace("\\", "/") if arg.startswith("-UnrealExe=") else arg for arg in old["command"]["args"]]
    if plan["command"] != expected or sum(arg.startswith("-UnrealExe=") for arg in expected["args"]) != 1:
        raise RuntimeError("Official command changed beyond new owned launcher path")


def inventory(driver, mod, root):
    mod._path(root)
    return {"sdk_root": str(root), "exists": root.exists(), "files": driver.inventory(mod, root) if root.exists() else []}


def prepare(token, launcher_sha):
    driver, mod, old_fixed = guards()
    driver.closed();driver.fixed(mod, old_fixed)
    old = prior_plan(driver, mod)
    if token == old["author_token"]:
        raise RuntimeError("Previous author token cannot be reused")
    if not re.fullmatch(r"[0-9a-f]{64}", launcher_sha) or driver.sha(mod._path(LAUNCHER, file=True)) != launcher_sha:
        raise RuntimeError("Explicit reviewed built launcher SHA required")
    paths = [Path(row["path"]) for row in old_fixed["fixed_input_hashes"]]
    paths += author_closure(driver, mod, token)
    paths += [Path(__file__), PRIOR_DRIVER, PRIOR_PLAN, PRIOR_RUN, LAUNCHER,
              HERE / "headless_cooker_launcher.cpp", HERE / "Build-HeadlessLauncher.ps1",
              HERE / "owned_sdk_job.py", CMD, PWSH, COOK_SCRIPT, HERE / "author-attempt/AUTHOR_RUN.json", HERE / "SDK_JOB_REVIEW.json"]
    pins = [load_prior().pin(driver, mod, path) for path in sorted(set(paths))]
    roots = [driver.SDK / f"Stalker2/SavedMods/{kind}/ZoneFPVThermal/Windows/NewContent/Windows" for kind in ("Cooked", "Staged")]
    responses = []
    for row in old["response_files"]:
        path = mod._path(Path(row["path"]))
        responses.append({"path": str(path), "exists": path.exists(),
                          "file": load_prior().pin(driver, mod, path) if path.exists() else None})
    command = dict(old["command"])
    command["args"] = ["-UnrealExe=" + str(LAUNCHER).replace("\\", "/") if arg.startswith("-UnrealExe=") else arg for arg in old["command"]["args"]]
    plan = {"state": "headless_visible_hair_prepared_not_launched", "headless": True, "driver_path": str(Path(__file__)),
            "driver_sha256": driver.sha(Path(__file__)), "author_token": token, "deadline_seconds": DEADLINE_SECONDS,
            "job_wrapper_sha256": driver.sha(HERE / "owned_sdk_job.py"), "cmd_sha256": driver.sha(CMD), "root_executable_sha256": driver.sha(PWSH),
            "source_package_names": PACKAGES, "expected_registry_records": 6, "pins": pins,
            "exact_child_deletion_targets": [str(root) for root in roots],
            "current_bounded_owned_output_inventory": [inventory(driver, mod, root) for root in roots],
            "response_files": responses, "command": command, "launcher_receipt_path": str(RECEIPT),
            "launcher_sha256": launcher_sha, "previous_successful_cook_receipt_sha256": PRIOR_RUN_SHA,
            "rationale": "Reuse proven official headless command for the same five source packages; only existing stencil PP reauthored.",
            "automatic_retry": False, "manual_delete": False, "installed": False}
    verify(driver, mod, plan);driver.fixed(mod, old_fixed)
    mod._write_new(PLAN, plan)
    print(json.dumps({"state": plan["state"], "plan": str(PLAN), "sha256": driver.sha(PLAN)}))


def run(plan_sha):
    driver, mod, old_fixed = guards()
    if not re.fullmatch(r"[0-9a-f]{64}", plan_sha) or driver.sha(PLAN) != plan_sha:
        raise RuntimeError("Explicit reviewed headless plan hash required")
    plan = json.loads(PLAN.read_text(encoding="utf-8-sig"))
    verify(driver, mod, plan)
    driver.closed()
    roots = [Path(path) for path in plan["exact_child_deletion_targets"]]
    expected = [driver.SDK / f"Stalker2/SavedMods/{kind}/ZoneFPVThermal/Windows/NewContent/Windows" for kind in ("Cooked", "Staged")]
    if roots != expected:
        raise RuntimeError("Exact owned official output roots changed")
    mod._path(ATTEMPT, absent=True).mkdir(exist_ok=False)
    rows = []
    for label, root, before in zip(("Cooked", "Staged"), roots, plan["current_bounded_owned_output_inventory"]):
        if inventory(driver, mod, root) != before:
            raise RuntimeError("Owned output presence/inventory changed before backup")
        for item in before["files"]:
            source = mod._path(root / item["relative_path"], file=True)
            target = mod._path(ATTEMPT / "before-owned-sdk" / label / item["relative_path"], absent=True)
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, target)
            if driver.sha(source) != item["sha256"] or driver.sha(target) != item["sha256"]:
                raise RuntimeError("Bounded owned output backup verification failed")
            rows.append({"source": str(source), "backup": str(target), **item})
        if inventory(driver, mod, root) != before:
            raise RuntimeError("Owned output presence/inventory changed during backup")
    for row in plan["response_files"]:
        path = Path(row["path"])
        if path.exists() != row["exists"]:
            raise RuntimeError("Response presence changed")
        if not row["exists"]:
            continue
        if load_prior().pin(driver, mod, path) != row["file"]:
            raise RuntimeError("Response changed before backup")
        target = mod._path(ATTEMPT / "before-owned-sdk/ResponseFiles" / path.name, absent=True)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(path, target)
        if driver.sha(target) != row["file"]["sha256"] or load_prior().pin(driver, mod, path) != row["file"]:
            raise RuntimeError("Response backup verification failed")
        rows.append({"source": str(path), "backup": str(target), **row["file"]})
    verify(driver, mod, plan)
    if driver.sha(PLAN) != plan_sha:
        raise RuntimeError("Reviewed plan changed during backup")
    mod._write_new(ATTEMPT / "BACKUP.json", {"state": "bounded_previous_output_backup_verified", "files": rows,
                    "root_presence_inventory": plan["current_bounded_owned_output_inventory"], "response_presence_inventory": plan["response_files"], "plan_sha256": plan_sha})
    start = datetime.datetime.now(datetime.timezone.utc).isoformat()
    command = plan["command"]
    mod._write_new(ATTEMPT / "launch-intent.json", {"state": "headless_official_visible_hair_intent", "plan_sha256": plan_sha,
                    "command": command, "started_utc": start, "launcher_sha256": plan["launcher_sha256"]})
    verify(driver, mod, plan)
    driver.fixed(mod, old_fixed)
    driver.closed()
    if driver.sha(PLAN) != plan_sha:
        raise RuntimeError("Reviewed plan changed before dispatch")
    job_result = owned_job().run_owned([str(PWSH), "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", str(COOK_SCRIPT)],
                  Path(command["cwd"]), ATTEMPT / "stdout.log", ATTEMPT / "owned-job.json", DEADLINE_SECONDS, plan["root_executable_sha256"])
    code = job_result["exit_code"] if job_result["state"] == "owned_job_completed" else 1460
    verify(driver, mod, plan)
    if driver.sha(PLAN) != plan_sha:
        raise RuntimeError("Reviewed plan changed during official cook")
    receipt_sha = driver.sha(RECEIPT) if RECEIPT.is_file() else None
    result = {"state": "headless_official_visible_hair_completed_requires_inventory_review", "headless": True,
              "exit_code": code, "pid": job_result["root_pid"], "owned_job_sha256": driver.sha(ATTEMPT / "owned-job.json"), "author_token": plan["author_token"], "plan_sha256": plan_sha,
              "started_utc": start, "ended_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
              "stdout_sha256": driver.sha(ATTEMPT / "stdout.log"), "launcher_receipt_sha256": receipt_sha,
              "backup_sha256": driver.sha(ATTEMPT / "BACKUP.json"), "protected_inputs_unchanged": True, "installed": False}
    mod._write_new(ATTEMPT / "COOK_RUN.json", result)
    print(json.dumps(result), flush=True)
    if code or receipt_sha is None:
        raise RuntimeError("Headless official cook failed or lacked actual launcher receipt; retain evidence, no retry")


if __name__ == "__main__":
    if len(sys.argv) == 4 and sys.argv[1] == "prepare":
        prepare(sys.argv[2], sys.argv[3])
    elif len(sys.argv) == 3 and sys.argv[1] == "run":
        run(sys.argv[2])
    else:
        raise RuntimeError("Explicit prepare FRESH_AUTHOR_TOKEN BUILT_LAUNCHER_SHA or run REVIEWED_PLAN_SHA required")
