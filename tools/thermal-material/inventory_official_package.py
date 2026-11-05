"""Read-only inventory/listing of this mod's successful official GSC staging.

This records packaging evidence only. It does not mount containers, install a
mod, launch the game, or certify shader-library opening/rendered pixels.
"""
from __future__ import annotations

import hashlib
import json
import subprocess
from datetime import datetime, timezone
from pathlib import Path


SOURCE = Path(__file__).resolve().parents[2]
NIGHT = SOURCE / "build/rc3-night"
SDK = Path("D:/EpicGames/STALKER2ZoneKit")
STAGED = SDK / "Stalker2/SavedMods/Staged/ZoneFPVThermal/Windows/NewContent"
TOOL = SDK / "Engine/Binaries/Win64/UnrealPak.exe"


def digest(path: Path) -> str:
    with path.open("rb") as handle:
        return hashlib.file_digest(handle, "sha256").hexdigest()


def owned_files(root: Path) -> list[Path]:
    if not root.is_dir() or root.is_symlink():
        raise RuntimeError(f"Missing or redirected owned staging root: {root}")
    resolved = root.resolve(strict=True)
    if resolved != STAGED.absolute():
        raise RuntimeError("The owned staging root was redirected")
    result = []
    for path in root.rglob("*"):
        if path.is_symlink() or not path.resolve(strict=True).is_relative_to(resolved):
            raise RuntimeError(f"Redirected staging entry: {path}")
        if path.is_file():
            result.append(path)
        if len(result) > 256:
            raise RuntimeError("Unexpected staging scope: more than 256 files")
    result.sort()
    if sum(path.stat().st_size for path in result) > 512 * 1024 * 1024:
        raise RuntimeError("Unexpected staging scope: more than 512 MiB")
    return result


def main() -> int:
    receipt_path = NIGHT / "official-cook.json"
    receipt_bytes = receipt_path.read_bytes()
    receipt = json.loads(receipt_bytes.decode("utf-8-sig"))
    if receipt.get("exit_code") != 0 or receipt.get("state") != "official_pipeline_completed_requires_inventory_review":
        raise RuntimeError("Official pipeline has not completed successfully")
    if receipt.get("author_token") != "ec59749e4a194d4b810965ec04cac134":
        raise RuntimeError("Staging is not linked to the accepted material author bundle")
    content = SDK / "Stalker2/Mods/ZoneFPVThermal/Content/Thermal"
    expected_sources = {content / "M_PP_ThermalComposite.uasset", content / "M_ThermalEncoder.uasset"}
    holder_evidence = None
    if receipt.get("holder_author_token"):
        holder_path = Path(__file__).resolve().parent / "Saved/thermal-holder-success.json"
        holder_bytes = holder_path.read_bytes()
        holder = json.loads(holder_bytes.decode("utf-8-sig"))
        holder_run = json.loads((NIGHT / "thermal-holder-run.json").read_text(encoding="utf-8-sig"))
        holder_source = content / "BP_ThermalRetentionHolder.uasset"
        if (holder.get("state") != "editor_holder_asset_authored"
                or holder.get("build_token") != receipt["holder_author_token"]
                or holder_run.get("build_token") != receipt["holder_author_token"]
                or holder_run.get("exit_code") != 0 or holder_run.get("source_materials_preserved") is not True
                or Path(holder.get("source_asset", "")).absolute() != holder_source.absolute()
                or holder.get("generated_class") != "/ZoneFPVThermal/Thermal/BP_ThermalRetentionHolder.BP_ThermalRetentionHolder_C"
                or holder.get("reference_cap") != 2177 or holder.get("cdo_default_readback_verified") is not True
                or digest(holder_source) != holder.get("source_asset_sha256")
                or digest(Path(__file__).resolve().parent / "author_holder.py") != holder.get("author_script_sha256")):
            raise RuntimeError("Holder is not linked to its successful SDK author evidence")
        expected_sources.add(holder_source)
        holder_evidence = {"path": str(holder_path), "sha256": hashlib.sha256(holder_bytes).hexdigest(),
                           "build_token": holder["build_token"], "runtime_gc_retention_verified": False}
    if {Path(asset["path"]).absolute() for asset in receipt["source_assets"]} != {p.absolute() for p in expected_sources}:
        raise RuntimeError("Cook receipt source inventory does not match the accepted owned assets")
    for asset in receipt["source_assets"]:
        if digest(Path(asset["path"])) != asset["sha256"]:
            raise RuntimeError("Authored source changed after cook")
    if not TOOL.is_file() or TOOL.is_symlink():
        raise RuntimeError("SDK UnrealPak is missing or redirected")
    files = owned_files(STAGED)
    containers = [p for p in files if p.suffix.lower() in {".pak", ".utoc", ".ucas"}]
    if not containers or {p.suffix.lower() for p in containers} != {".pak", ".utoc", ".ucas"}:
        raise RuntimeError("Official staging does not contain all three expected container types")
    output = NIGHT / ("official-inventory-" + datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ"))
    output.mkdir()
    inventory = [{"relative_path": p.relative_to(STAGED).as_posix(), "bytes": p.stat().st_size,
                  "sha256": digest(p)} for p in files]
    expected = {row["relative_path"]: row["sha256"] for row in inventory}
    report = {"schema": 1, "state": "container_listing_running", "created_utc": datetime.now(timezone.utc).isoformat(),
              "official_cook_receipt": str(receipt_path), "official_cook_receipt_sha256": hashlib.sha256(receipt_bytes).hexdigest(),
              "staged_root": str(STAGED), "tool": str(TOOL), "tool_sha256": digest(TOOL),
              "source_asset_count": len(expected_sources), "holder_authoring_receipt": holder_evidence,
              "files": inventory, "container_listings": [], "game_launched": False, "installed": False,
              "shader_library_open_verified": False, "live_visual_qa_verified": False}
    report_path = output / "inventory.json"

    def save() -> None:
        report_path.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")

    save()
    for index, container in enumerate(containers):
        listing = output / (f"{index:02d}-" + container.name + ".list.log")
        command = [str(TOOL), str(container), "-List"]
        # Absolute argument list, no shell, and only our exact owned containers.
        with listing.open("wb") as handle:
            try:
                run = subprocess.run(command, stdout=handle, stderr=subprocess.STDOUT, timeout=60, check=False)
                exit_code = run.returncode
            except subprocess.TimeoutExpired:
                exit_code = None
        unchanged = digest(container) == expected[container.relative_to(STAGED).as_posix()]
        report["container_listings"].append({"container": str(container), "command": command,
                                               "exit_code": exit_code, "log": str(listing),
                                               "log_sha256": digest(listing), "container_unchanged": unchanged})
        save()
        if not unchanged:
            raise RuntimeError("Container changed during read-only listing")
    if receipt_path.read_bytes() != receipt_bytes or owned_files(STAGED) != files:
        raise RuntimeError("Staging/receipt changed during inventory")
    for path in files:
        if digest(path) != expected[path.relative_to(STAGED).as_posix()]:
            raise RuntimeError("Staged file changed during inventory")
    report["state"] = "listed_requires_content_and_dependency_review"
    report["all_listing_commands_exit_zero"] = all(row["exit_code"] == 0 for row in report["container_listings"])
    report["completed_utc"] = datetime.now(timezone.utc).isoformat()
    save()
    print(json.dumps({"report": str(report_path), "containers": len(containers),
                      "all_listing_commands_exit_zero": report["all_listing_commands_exit_zero"]}))
    return 0 if report["all_listing_commands_exit_zero"] else 2


if __name__ == "__main__":
    raise SystemExit(main())
