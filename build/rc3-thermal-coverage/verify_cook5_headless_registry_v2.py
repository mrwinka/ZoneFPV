"""Data-only verification of all six cook5 registry records and GFD tags."""
from pathlib import Path
import hashlib
import importlib.util
import json
import sys

if not __debug__:
    raise RuntimeError("Normal Python required")
HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
PARSER = ROOT / "build/rc3-cook4-registry/parse_registry.py"
PARSER_SHA = "2c99916faf1c76db53fbe6666f067d542e47d881aee2f55a5d83bf0b5af53fa8"


def main():
    sys.dont_write_bytecode = True
    if hashlib.sha256(PARSER.read_bytes()).hexdigest() != PARSER_SHA:
        raise RuntimeError("Reviewed data-only registry parser changed")
    spec = importlib.util.spec_from_file_location("cook5_headless_registry_parser", PARSER)
    parser = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(parser)
    inventory_path = HERE / "cook-v2/cook5-headless-attempt/inventory/inventory.json"
    inventory = json.loads(inventory_path.read_text(encoding="utf-8-sig"))
    attempt = HERE / "cook-v2/cook5-headless-attempt"
    run_path = attempt / "COOK_RUN.json"
    run = json.loads(run_path.read_text(encoding="utf-8-sig"))
    receipt_path = attempt / "launcher-receipt.json"
    receipt = json.loads(receipt_path.read_text(encoding="utf-8-sig"))
    plan_path = HERE / "cook5-headless-plan-v2.json"
    plan = json.loads(plan_path.read_text(encoding="utf-8-sig"))
    receipt_sha = hashlib.sha256(receipt_path.read_bytes()).hexdigest()
    if (inventory.get("headless") is not True or run.get("headless") is not True or run.get("exit_code") != 0
            or receipt.get("headless") is not True or receipt.get("state") != "child_created_suspended_pre_execution"
            or Path(plan.get("launcher_receipt_path", "")) != receipt_path
            or run.get("author_token") != plan.get("author_token")
            or run.get("plan_sha256") != hashlib.sha256(plan_path.read_bytes()).hexdigest()
            or inventory["cook_receipt_sha256"] != hashlib.sha256(run_path.read_bytes()).hexdigest()
            or inventory.get("launcher_receipt_sha256") != receipt_sha or run.get("launcher_receipt_sha256") != receipt_sha):
        raise RuntimeError("Headless registry/cook/launcher receipt lineage differs")
    matches = [row for row in inventory["files"] if row["label"] == "Cooked" and row["relative_path"] == "Stalker2/Mods/ZoneFPVThermal/AssetRegistry.bin"]
    if len(matches) != 1:
        raise RuntimeError("Exactly one snapshotted registry required")
    row = matches[0]
    for path in (Path(row["path"]), Path(row["snapshot"])):
        if path.stat().st_size != row["bytes"] or hashlib.sha256(path.read_bytes()).hexdigest() != row["sha256"]:
            raise RuntimeError("Registry changed after cook snapshot")
    parsed = parser.parse(Path(row["snapshot"]).read_bytes(), layout=parser.LAYOUT)
    prefix = "/ZoneFPVThermal/Thermal/"
    expected = {
        prefix + "BP_ThermalRetentionHolder.BP_ThermalRetentionHolder": "/Script/Engine.Blueprint",
        prefix + "BP_ThermalRetentionHolder.BP_ThermalRetentionHolder_C": "/Script/Engine.BlueprintGeneratedClass",
        prefix + "M_PP_ThermalComposite.M_PP_ThermalComposite": "/Script/Engine.Material",
        prefix + "M_PP_ThermalStencilComposite.M_PP_ThermalStencilComposite": "/Script/Engine.Material",
        prefix + "M_ThermalEncoder.M_ThermalEncoder": "/Script/Engine.Material",
        "/ZoneFPVThermal/ZoneFPVThermal.ZoneFPVThermal": "/Script/GameFeatures.GameFeatureData",
    }
    actual = {asset["object_path"]: asset["class_path"] for asset in parsed["assets"]}
    if parsed["asset_count"] != 6 or parsed["package_count"] != 5 or actual != expected or not parsed["all_bytes_consumed"]:
        raise RuntimeError("Cook5 exact six object/class records differ")
    gfd = next(asset for asset in parsed["assets"] if asset["class_path"] == "/Script/GameFeatures.GameFeatureData")
    if gfd["tags"].get("PrimaryAssetName") != "ZoneFPVThermal" or gfd["tags"].get("PrimaryAssetType") != "GameFeatureData":
        raise RuntimeError("Canonical GFD primary asset tags differ")
    review = {"accepted": True, "state": "cook5_headless_registry_exact_six_records_parsed", "registry_sha256": row["sha256"],
              "headless": True, "launcher_receipt_sha256": receipt_sha,
              "record_count": 6, "package_names": sorted({asset["package_name"] for asset in parsed["assets"]}),
              "records": parsed["assets"], "parser_sha256": PARSER_SHA,
              "inventory_sha256": hashlib.sha256(inventory_path.read_bytes()).hexdigest(),
              "all_bytes_consumed": True, "game_mount_or_shader_verified": False}
    path = HERE / "cook5-headless-registry-review-v2.json"
    with path.open("x", encoding="utf-8") as stream:
        json.dump(review, stream, indent=2)
        stream.write("\n")
    print("PASS exact six registry object/class records across five packages; no engine execution")


if __name__ == "__main__":
    if len(sys.argv) != 1:
        raise RuntimeError("No implicit alternate registry inputs accepted")
    main()
