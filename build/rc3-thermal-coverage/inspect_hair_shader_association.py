"""Read-only fresh source/cook shader-map association, not a GPU visual test."""
from pathlib import Path
import hashlib
import json

import run_cook5_headless_once_v2 as cook

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
PP = '/ZoneFPVThermal/Thermal/M_PP_ThermalStencilComposite'

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def main():
    driver, mod, old = cook.guards()
    plan = json.loads(cook.PLAN.read_text()); cook.verify(driver, mod, plan)
    inventory_path = cook.ATTEMPT / 'inventory/inventory.json'
    inventory = json.loads(inventory_path.read_text())
    prefix = 'Stalker2/Mods/ZoneFPVThermal/Content/'
    def output(name):
        rows = [row for row in inventory['files'] if row['label'] == 'Cooked' and row['relative_path'] == prefix + name]
        assert len(rows) == 1
        row = rows[0]; path = mod._path(Path(row['snapshot']), file=True)
        assert path.stat().st_size == row['bytes'] and sha(path) == row['sha256']
        return path
    info = output('ShaderAssetInfo-ZoneFPVThermal-PCD3D_SM6-PCD3D_SM6.assetinfo.json')
    archive = output('ShaderArchive-ZoneFPVThermal-PCD3D_SM6-PCD3D_SM6.ushaderbytecode')
    export = output('Thermal/M_PP_ThermalStencilComposite.uexp')
    associations = json.loads(info.read_text())['ShaderCodeToAssets']
    materials = [asset for row in associations for asset in row['Assets']]
    assert len(materials) == len(set(materials)) == 3 and set(materials) == {
        PP, '/ZoneFPVThermal/Thermal/M_PP_ThermalComposite', '/ZoneFPVThermal/Thermal/M_ThermalEncoder'}
    pp = [row['ShaderMapHash'] for row in associations if PP in row['Assets']]
    assert len(pp) == 1 and len(pp[0]) == 40 and pp[0].upper() != '1E2094F30BF40E78A4B5C428812D5A0529428B37'
    raw_map = bytes.fromhex(pp[0]); assert raw_map in archive.read_bytes() and raw_map in export.read_bytes()
    paths = [Path(__file__), inventory_path, cook.ATTEMPT / 'COOK_RUN.json', cook.ATTEMPT / 'owned-job.json',
             HERE / 'author-attempt/thermal-authoring.json', HERE / 'author-attempt/AUTHOR_RUN.json',
             HERE / 'cook5-headless-registry-review-v2.json', info, archive, export]
    pins = {path.relative_to(ROOT).as_posix(): sha(path) for path in paths}
    result = {'state': 'fresh_private_PP_map_associated_with_actual_export_and_SM6_archive',
              'evidence_sha256': pins, 'material_associations': associations, 'PP_shader_map': pp[0],
              'previous_installed_PP_shader_map': '1E2094F30BF40E78A4B5C428812D5A0529428B37',
              'current_map_in_archive': True, 'current_map_in_PP_export': True, 'fresh_map_differs_from_installed': True,
              'private_package_count': 5, 'registry_object_count': 6, 'GPU_visual_verified': False,
              'actual_dog_Hair7_proven': False, 'target_writes': 0}
    cook.verify(driver, mod, plan)
    for name, digest in pins.items():
        assert sha(ROOT / name) == digest
    output_path = HERE / 'HAIR_SHADER_ASSOCIATION.json'
    with output_path.open('x', encoding='utf-8') as stream:
        json.dump(result, stream, indent=2); stream.write('\n')
    print(json.dumps({'report_sha256': sha(output_path), 'PP_shader_map': pp[0]}))

if __name__ == '__main__':
    main()
