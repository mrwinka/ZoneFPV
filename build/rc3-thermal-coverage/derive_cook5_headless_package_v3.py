"""Workspace-only cook5 metadata derivation using the unchanged reviewed builder."""
from pathlib import Path
import hashlib
import importlib.util
import json
import re
import sys

if not __debug__:
    raise RuntimeError("Normal Python required")
HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
BUILDER = ROOT / "build/rc3-runtime-package-metadata/build_candidate.py"
BUILDER_SHA = "aeb76ee734bb3c37cf856c77d863c400d48ad384ec80f3a4b24947ca4296fc50"
PLAN = HERE / "cook5-headless-plan-v2.json"
COOK = HERE / "cook-v2/cook5-headless-attempt"
OUTPUT = HERE / "package-candidate"
REGISTRY_REVIEW = HERE / "cook5-headless-registry-review-v2.json"
CURRENT_RUNTIME_RECEIPT = ROOT / "build/rc3-thermal-coverage/LOCAL_INSTALL.json"
CURRENT_RUNTIME_SHA = "e7f1e2fe32ccd68cb2fc26f909e54d97b3e49d5ec26232e98a5614b0f1bc3210"
ASSET_OWNER_RECEIPT = ROOT / "build/rc3-signed-depth-diagnostic/ASSET_OWNER_INSTALL.json"
ASSET_OWNER_SHA = "409ad105da2a7d75aa82ac89adebcea79c2a2e404231c46ce7b38bebec3138a5"
PACKAGES = {
    "/ZoneFPVThermal/ZoneFPVThermal",
    "/ZoneFPVThermal/Thermal/M_PP_ThermalComposite",
    "/ZoneFPVThermal/Thermal/M_PP_ThermalStencilComposite",
    "/ZoneFPVThermal/Thermal/M_ThermalEncoder",
    "/ZoneFPVThermal/Thermal/BP_ThermalRetentionHolder",
}


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def read(path):
    return json.loads(Path(path).read_text(encoding="utf-8-sig"))


def exact_packages(names):
    return isinstance(names, list) and len(names) == 5 and set(names) == PACKAGES


def current_binding(mod):
    for path in (CURRENT_RUNTIME_RECEIPT, ASSET_OWNER_RECEIPT):
        mod.no_alias(path)
    assert sha(CURRENT_RUNTIME_RECEIPT) == CURRENT_RUNTIME_SHA, "Current runtime receipt changed"
    assert sha(ASSET_OWNER_RECEIPT) == ASSET_OWNER_SHA, "Separate asset-owner receipt changed"
    runtime, owner = read(CURRENT_RUNTIME_RECEIPT), read(ASSET_OWNER_RECEIPT)
    assert runtime["state"] == "thermal_coverage_runtime_installed_unverified_in_game"
    assert owner["state"] == "signed_depth_diagnostic_assets_installed_unverified_in_game"
    assert runtime["verified_runtime_files"] == len(runtime["runtime_hashes"]) == 134
    assert Path(runtime["asset_owner_receipt"]) == ASSET_OWNER_RECEIPT
    assert runtime["asset_owner_receipt_sha256"] == ASSET_OWNER_SHA
    assert Path(runtime["paks_root"]).resolve() == Path(owner["paks_root"]).resolve()
    assert Path(runtime["target"]).resolve().parents[4] / "Content/Paks/~mods" == Path(owner["paks_root"]).resolve()
    assert owner["mount_binding"]["root_mount_receipt_sha256"] == "98d428add05925b23aa8f15a5f5339584b9230f0156030cd58d04d14ee00027e"
    assert owner["parent_asset_owner_receipt_sha256"] == "f17e2e8dd69e05cbff4f30827573a4afaeb093315f077bbb3c043d62e7036e0e"
    for key in ("mount_binding", "assets", "asset_hashes", "asset_identities"):
        assert runtime[key] == owner[key], "Runtime lost separate asset ownership: " + key
    assert runtime["mount_binding"]["transaction"] == owner["transaction"]
    return {"current_runtime_receipt": str(CURRENT_RUNTIME_RECEIPT),
            "current_runtime_receipt_sha256": CURRENT_RUNTIME_SHA,
            "asset_owner_receipt": str(ASSET_OWNER_RECEIPT),
            "asset_owner_receipt_sha256": ASSET_OWNER_SHA}


def configured():
    sys.dont_write_bytecode = True
    assert sha(BUILDER) == BUILDER_SHA, "Reviewed base builder changed"
    spec = importlib.util.spec_from_file_location("cook5_headless_reused_package_builder", BUILDER)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    for path in (HERE, OUTPUT, BUILDER, PLAN, REGISTRY_REVIEW):
        mod.no_alias(path)
    binding = current_binding(mod)
    plan, run = read(PLAN), read(COOK / "COOK_RUN.json")
    inventory_path = COOK / "inventory/inventory.json"
    inventory, registry_review = read(inventory_path), read(REGISTRY_REVIEW)
    assert exact_packages(plan["source_package_names"]) and plan["expected_registry_records"] == 6
    assert isinstance(plan["author_token"], str) and plan["author_token"]
    assert run["exit_code"] == 0 and run["author_token"] == plan["author_token"]
    assert run["plan_sha256"] == sha(PLAN) and run["protected_inputs_unchanged"] is True
    assert run["headless"] is True and inventory["headless"] is True and registry_review["headless"] is True
    receipt_path = Path(plan["launcher_receipt_path"])
    mod.no_alias(receipt_path)
    assert receipt_path == COOK / "launcher-receipt.json"
    receipt = read(receipt_path)
    receipt_sha = sha(receipt_path)
    assert run["launcher_receipt_sha256"] == inventory["launcher_receipt_sha256"] == registry_review["launcher_receipt_sha256"] == receipt_sha
    assert receipt["headless"] is True and receipt["state"] == "child_created_suspended_pre_execution"
    assert type(receipt["child_pid"]) is int and receipt["child_pid"] > 0
    child = mod.SDK / "Stalker2/Binaries/Win64/Stalker2ModEditor-Win64-Shipping-Cmd.exe"
    assert Path(receipt["child_executable"]) == child and Path(receipt["cwd"]) == child.parent
    assert receipt["child_sha256"] == "efc409414e50c02a345938afa03ac0d3c597c651da6bd27d17eab381a355c830"
    arguments = receipt["child_arguments"]
    assert isinstance(arguments, list) and arguments and all(isinstance(a, str) for a in arguments)
    assert arguments[-1] == "-NullRHI" and arguments.count("-NullRHI") == 1
    assert re.search(r'(?:^|\s)"?-NullRHI"?(?:\s|$)', receipt["child_command_line"])
    assert inventory["cook_receipt_sha256"] == sha(COOK / "COOK_RUN.json")
    assert len(inventory["listings"]) == 3 and all(row["exit_code"] == 0 for row in inventory["listings"])
    for row in inventory["listings"]:
        log = Path(row["list_log"])
        mod.no_alias(log)
        assert log.is_absolute() and log.is_relative_to(COOK / "inventory") and sha(log) == row["list_sha256"], "Listing log changed or escaped inventory"
    assert inventory["expected_packages_verified"] is True and exact_packages(inventory["expected_package_names"])
    pins = {}
    for row in plan["pins"]:
        path = Path(row["path"])
        mod.no_alias(path)
        assert path.is_absolute() and path not in pins and path.stat().st_size == row["bytes"] and sha(path) == row["sha256"], str(path)
        pins[path] = row["sha256"]
    driver = Path(plan["driver_path"])
    mod.no_alias(driver)
    assert driver == HERE / "run_cook5_headless_once_v2.py" and sha(driver) == plan["driver_sha256"]
    source_assets = {mod.MOD / ("Content/" + name.removeprefix("/ZoneFPVThermal/") + ".uasset") for name in PACKAGES}
    assert source_assets.issubset(pins), "Every source package must remain pinned"
    outputs = {}
    for row in inventory["files"]:
        path, snapshot = Path(row["path"]), Path(row["snapshot"])
        assert path.is_absolute() and snapshot.is_absolute() and path not in outputs
        assert snapshot.is_relative_to(COOK / "inventory"), "Snapshot escaped inventory"
        for candidate in (path, snapshot):
            mod.no_alias(candidate)
            assert candidate.stat().st_size == row["bytes"] and sha(candidate) == row["sha256"], str(candidate)
        outputs[path] = row["sha256"]
    registry = mod.COOKED / "AssetRegistry.bin"
    required = {registry, *(mod.STAGED / (mod.BASE + ext) for ext in (".pak", ".utoc", ".ucas"))}
    assert required.issubset(outputs), "Fresh registry and all three staged containers required"
    assert registry_review["accepted"] is True and registry_review["registry_sha256"] == outputs[registry]
    assert registry_review["record_count"] == 6 and exact_packages(registry_review["package_names"])
    expected = {(name, name.rsplit("/", 1)[1], "/Script/Engine.Material") for name in PACKAGES if "/M_" in name}
    expected.add(("/ZoneFPVThermal/ZoneFPVThermal", "ZoneFPVThermal", "/Script/GameFeatures.GameFeatureData"))
    holder = "/ZoneFPVThermal/Thermal/BP_ThermalRetentionHolder"
    expected.update({(holder, "BP_ThermalRetentionHolder", "/Script/Engine.Blueprint"),
                     (holder, "BP_ThermalRetentionHolder_C", "/Script/Engine.BlueprintGeneratedClass")})
    rows = registry_review["records"]
    assert len(rows) == 6 and {(r["package_name"], r["asset_name"], r["class_path"]) for r in rows} == expected, "Registry class mapping differs"
    stdout = COOK / "stdout.log"
    mod.no_alias(stdout)
    assert sha(stdout) == run["stdout_sha256"]
    owned_job_path = COOK / "owned-job.json"
    mod.no_alias(owned_job_path)
    owned_job = read(owned_job_path)
    assert sha(owned_job_path) == run["owned_job_sha256"]
    assert owned_job["state"] == "owned_job_completed" and owned_job["exit_code"] == 0
    assert owned_job["job_active_on_completion"] == 0 and owned_job["timed_out"] is False
    assert owned_job["deadline_seconds"] == 1800 and owned_job["assigned_before_resume"] is True
    mod.HERE = OUTPUT
    mod.INPUTS = {**mod.INPUTS, **pins, **outputs, BUILDER: BUILDER_SHA, PLAN: sha(PLAN),
                  CURRENT_RUNTIME_RECEIPT: CURRENT_RUNTIME_SHA, ASSET_OWNER_RECEIPT: ASSET_OWNER_SHA,
                  Path(__file__): sha(Path(__file__)), driver: plan["driver_sha256"],
                  inventory_path: sha(inventory_path), COOK / "COOK_RUN.json": sha(COOK / "COOK_RUN.json"),
                  stdout: run["stdout_sha256"], owned_job_path: sha(owned_job_path), REGISTRY_REVIEW: sha(REGISTRY_REVIEW), receipt_path: receipt_sha}
    mod.frozen_inputs()
    lineage = {**binding, "wrapper_sha256": sha(Path(__file__)), "base_builder_sha256": BUILDER_SHA,
               "plan_sha256": sha(PLAN), "cook5_inventory_sha256": sha(inventory_path),
               "cook_receipt_sha256": sha(COOK / "COOK_RUN.json"), "registry_review_sha256": sha(REGISTRY_REVIEW),
               "headless": True, "launcher_receipt_sha256": receipt_sha,
               "source_package_names": sorted(PACKAGES), "source_package_count": 5, "registry_record_count": 6}
    return mod, lineage


def main():
    assert len(sys.argv) == 2 and sys.argv[1] in {"prepare", "build"}, "Explicit prepare/build required"
    mod, lineage = configured()
    # Bind each new base-builder receipt at its exclusive creation. The shared
    # builder and immutable historical inputs are not modified or discarded.
    binding = {key: lineage[key] for key in ("current_runtime_receipt", "current_runtime_receipt_sha256",
                                            "asset_owner_receipt", "asset_owner_receipt_sha256")}
    original_write_new = mod.write_new
    def write_bound_receipt(path, data):
        if Path(path) in (OUTPUT / "PREPARED.json", OUTPUT / "BUILT.json"):
            value = json.loads(data.decode("utf-8"))
            assert not set(binding).intersection(value), "Base receipt unexpectedly owns current-binding keys"
            value.update(binding)
            data = (json.dumps(value, indent=2) + "\n").encode("utf-8")
        original_write_new(path, data)
    mod.write_new = write_bound_receipt
    if sys.argv[1] == "prepare":
        OUTPUT.mkdir(exist_ok=False)
        mod.prepare()
        receipt = {**lineage, "state": "workspace_cook5_headless_derivation_prepared",
                   "prepared_sha256": sha(OUTPUT / "PREPARED.json"),
                   "descriptor_delta": {"Mod": True, "ExplicitlyLoaded": True}, "installed": False}
        mod.write_new(OUTPUT / "DERIVATION.json", (json.dumps(receipt, indent=2) + "\n").encode())
    else:
        receipt = read(OUTPUT / "DERIVATION.json")
        review = read(OUTPUT / "package-independent-review.json")
        prepared = read(OUTPUT / "PREPARED.json")
        assert all(prepared.get(key) == value for key, value in binding.items()), "Prepared current runtime/asset-owner binding changed"
        assert all(receipt.get(key) == value for key, value in lineage.items()), "Cook5 derivation lineage changed"
        assert receipt["state"] == "workspace_cook5_headless_derivation_prepared" and receipt["prepared_sha256"] == sha(OUTPUT / "PREPARED.json")
        assert review["wrapper_sha256"] == lineage["wrapper_sha256"] and review["derivation_sha256"] == sha(OUTPUT / "DERIVATION.json")
        mod.build()
    configured()


if __name__ == "__main__":
    main()
