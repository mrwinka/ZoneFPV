"""Snapshot one successful official cook5 and list current containers read-only.

No cook, editor, game launch, packaging or installation. The current official
UnrealPak tool is used solely for three -List operations after explicit launch.
"""
from pathlib import Path
import importlib.util
import json
import re
import shutil
import subprocess
import sys

if not __debug__:
    raise RuntimeError("Normal Python required")

HERE = Path(__file__).resolve().parent


def main(expected_driver_sha):
    sys.dont_write_bytecode = True
    path = HERE / "run_cook5_headless_once_v2.py"
    import hashlib
    if hashlib.sha256(path.read_bytes()).hexdigest() != expected_driver_sha:
        raise RuntimeError("Explicit reviewed cook5 driver hash required")
    spec = importlib.util.spec_from_file_location("cook5_headless_inventory_driver", path)
    fresh = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(fresh)
    driver, mod, old = fresh.guards()
    plan = json.loads(fresh.PLAN.read_text(encoding="utf-8-sig"))
    fresh.verify(driver, mod, plan)
    run_path = fresh.ATTEMPT / "COOK_RUN.json"
    run, run_sha = mod._json(run_path)
    if (run.get("exit_code") != 0 or run.get("author_token") != plan["author_token"]
            or run.get("plan_sha256") != driver.sha(fresh.PLAN)
            or run.get("stdout_sha256") != driver.sha(fresh.ATTEMPT / "stdout.log")
            or run.get("headless") is not True or run.get("protected_inputs_unchanged") is not True):
        raise RuntimeError("Cook5 successful receipt lineage failed")
    receipt_path = mod._path(Path(plan["launcher_receipt_path"]), file=True)
    receipt, receipt_sha = mod._json(receipt_path)
    arguments = receipt.get("child_arguments")
    child = driver.SDK / "Stalker2/Binaries/Win64/Stalker2ModEditor-Win64-Shipping-Cmd.exe"
    if (receipt_path != fresh.ATTEMPT / "launcher-receipt.json" or run.get("launcher_receipt_sha256") != receipt_sha
            or receipt.get("headless") is not True or receipt.get("state") != "child_created_suspended_pre_execution"
            or type(receipt.get("child_pid")) is not int or receipt["child_pid"] <= 0
            or Path(receipt.get("child_executable", "")) != child
            or receipt.get("child_sha256") != "efc409414e50c02a345938afa03ac0d3c597c651da6bd27d17eab381a355c830"
            or Path(receipt.get("cwd", "")) != child.parent
            or not isinstance(arguments, list) or not arguments or not all(isinstance(a, str) for a in arguments)
            or arguments[-1] != "-NullRHI" or arguments.count("-NullRHI") != 1
            or not re.search(r'(?:^|\s)"?-NullRHI"?(?:\s|$)', receipt.get("child_command_line", ""))):
        raise RuntimeError("Actual suspended headless child receipt differs")
    stdout_text = (fresh.ATTEMPT / "stdout.log").read_text(encoding="utf-8-sig", errors="strict")
    if "Cooked packages 5 Packages Remain 0 Total 5" not in stdout_text:
        raise RuntimeError("Actual official child did not report five completed cooked packages")
    roots = [Path(value) for value in plan["exact_child_deletion_targets"]]
    expected_roots = [driver.SDK / f"Stalker2/SavedMods/{kind}/ZoneFPVThermal/Windows/NewContent/Windows" for kind in ("Cooked", "Staged")]
    if roots != expected_roots:
        raise RuntimeError("Exact cook5 snapshot roots changed")
    output = mod._path(fresh.ATTEMPT / "inventory", absent=True)
    output.mkdir(exist_ok=False)
    rows = []
    for label, root in zip(("Cooked", "Staged"), roots):
        listing = driver.inventory(mod, root)
        for item in listing:
            source = mod._path(root / item["relative_path"], file=True)
            target = mod._path(output / label / item["relative_path"], absent=True)
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, target)
            if driver.sha(source) != item["sha256"] or driver.sha(target) != item["sha256"]:
                raise RuntimeError("Cook5 snapshot changed during copy")
            rows.append({"path": str(source), "snapshot": str(target), "label": label, **item})
        if driver.inventory(mod, root) != listing:
            raise RuntimeError("Cook5 owned output changed during snapshot")
    cooked_mod = roots[0] / "Stalker2/Mods/ZoneFPVThermal"
    actual_assets = sorted(path.relative_to(cooked_mod / "Content").as_posix()[:-7]
                           for path in (cooked_mod / "Content").rglob("*.uasset"))
    if actual_assets != sorted(fresh.NAMES):
        raise RuntimeError("Cooked package set is not exactly the five owned packages")
    containers_dir = roots[1] / "Stalker2/Mods/ZoneFPVThermal/Content/Paks/Windows"
    containers = [mod._path(containers_dir / (fresh.BASE + ext), file=True) for ext in (".pak", ".utoc", ".ucas")]
    if set(containers_dir.iterdir()) != set(containers) or any(path.stat().st_size <= 0 for path in containers):
        raise RuntimeError("Current official container set is not one nonempty exact triple")
    listings = []
    for container in containers:
        digest = driver.sha(container)
        log = output / (container.suffix[1:] + ".list.log")
        with log.open("xb") as stream:
            result = subprocess.run([str(driver.SDK / "Engine/Binaries/Win64/UnrealPak.exe"), str(container), "-List"],
                stdin=subprocess.DEVNULL, stdout=stream, stderr=subprocess.STDOUT, timeout=60,
                creationflags=subprocess.CREATE_NO_WINDOW)
        if result.returncode or driver.sha(container) != digest:
            raise RuntimeError("Official read-only container listing failed or input changed")
        text = log.read_text(encoding="utf-8-sig", errors="strict")
        if container.suffix in (".utoc", ".ucas"):
            mount = "../../../Stalker2/Mods/ZoneFPVThermal/Content/"
            entries = re.findall(r'LogIoStore: Display: "([^"]+)" offset:', text)
            packages = [name[len(mount):-7] for name in entries if name.startswith(mount) and name.endswith(".uasset")]
            if sorted(packages) != sorted(fresh.NAMES) or len(packages) != len(set(packages)):
                raise RuntimeError("IoStore does not contain exactly five owned packages")
            library = mount + "ShaderArchive-ZoneFPVThermal-PCD3D_SM6-PCD3D_SM6.ushaderbytecode"
            if entries.count(library) != 1 or entries.count("<ContainerHeader>") != 1 or not entries.count("<ShaderCode>"):
                raise RuntimeError("Expected mod shader library/chunks/header closure missing")
            if any(name not in (library, "<ContainerHeader>", "<ShaderCode>") and not name.endswith(".uasset") for name in entries):
                raise RuntimeError("Unexpected IoStore entry")
        listings.append({"container": str(container), "sha256": digest, "exit_code": result.returncode,
                         "list_log": str(log), "list_sha256": driver.sha(log)})
    response_dir = driver.SDK / "Engine/Programs/AutomationTool/Saved/ResponseFiles"
    for row in plan["response_files"]:
        source = mod._path(response_dir / Path(row["path"]).name, file=True)
        target = output / source.name
        digest = driver.sha(source)
        shutil.copy2(source, target)
        if driver.sha(source) != digest or driver.sha(target) != digest:
            raise RuntimeError("Current response snapshot changed")
        rows.append({"path": str(source), "snapshot": str(target), "label": "Response", "bytes": source.stat().st_size, "sha256": digest})
    fresh.verify(driver, mod, plan)
    driver.fixed(mod, old)
    if driver.sha(run_path) != run_sha:
        raise RuntimeError("Cook5 receipt changed")
    if driver.sha(receipt_path) != receipt_sha:
        raise RuntimeError("Headless launcher receipt changed during inventory")
    report = {"state": "official_cook5_headless_snapshotted_and_listed_requires_registry_shader_review",
              "cook_receipt_sha256": run_sha, "files": rows, "listings": listings,
              "headless": True, "launcher_receipt_sha256": receipt_sha,
              "expected_packages_verified": True, "expected_package_names": fresh.PACKAGES,
              "registry_class_verified": False, "game_activation_verified": False, "installed": False}
    mod._write_new(output / "inventory.json", report)
    print(json.dumps({"state": report["state"], "inventory": str(output / "inventory.json"), "sha256": driver.sha(output / "inventory.json")}))


if __name__ == "__main__":
    if len(sys.argv) != 2 or not re.fullmatch(r"[0-9a-f]{64}", sys.argv[1]):
        raise RuntimeError("Explicit reviewed cook5 driver SHA256 required")
    main(sys.argv[1])
