"""Create reviewable new-folder derivatives; no SDK/cook/target execution."""
from pathlib import Path
import hashlib
import json

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def replace_once(text, old, new):
    assert text.count(old) == 1, repr(old)
    return text.replace(old, new)

def write_new(name, text):
    with (HERE / name).open('x', encoding='utf-8', newline='\n') as stream:
        stream.write(text)

def main():
    before = ROOT / 'build/rc3-signed-depth-diagnostic'
    backup = (before / 'backup_sdk_sources.py').read_text(encoding='utf-8')
    backup = backup.replace('build/rc3-modular-coverage-retry/LOCAL_INSTALL.json', 'build/rc3-thermal-area-ready/LOCAL_INSTALL.json')
    backup = backup.replace('7aabe84d96e8c73d235c93c424d98a39bbab7c8b65816132134d83b590c9840a', '7b48a5e6222e0c2e51f6febeb334642f9c08afaa195fa430738af3a43111d884')
    backup = backup.replace('build/rc3-coverage-diagnostic/LOCAL_INSTALL.json', 'build/rc3-signed-depth-diagnostic/ASSET_OWNER_INSTALL.json')
    backup = backup.replace('f17e2e8dd69e05cbff4f30827573a4afaeb093315f077bbb3c043d62e7036e0e', '409ad105da2a7d75aa82ac89adebcea79c2a2e404231c46ce7b38bebec3138a5')
    backup = backup.replace('modular_coverage_runtime_installed_unverified_in_game', 'thermal_area_ready_runtime_installed_unverified_in_game')
    backup = backup.replace('verified_five_source_backup_before_whitehot_author', 'verified_five_source_backup_before_visible_hair_author')
    write_new('backup_sdk_sources.py', backup)

    author = (ROOT / 'tools/thermal-material/author_material.py').read_text(encoding='utf-8')
    author = replace_once(author, 'ROOT = Path(__file__).resolve().parent',
                          'ROOT = Path(__file__).resolve().parents[2] / "tools" / "thermal-material"')
    helper = '''def readback_visible_hair_graph(composite, uv, nodes, scene_inputs, code):
    # In-memory native UObject readback after recompile and again after save;
    # not a claim of independent deserialize or GPU permutation inspection.
    actual_code = str(composite.get_editor_property("code"))
    if actual_code != code or composite.get_editor_property("output_type") != unreal.CustomMaterialOutputType.CMOT_FLOAT3:
        raise RuntimeError("VisibleHair custom code/output readback mismatch")
    if str(uv.get_editor_property("code")) != SCENE_BUFFER_UV_CODE or uv.get_editor_property("output_type") != unreal.CustomMaterialOutputType.CMOT_FLOAT2:
        raise RuntimeError("VisibleHair shared UV readback mismatch")
    texture_ids = {}
    for name, expected in scene_inputs:
        actual = nodes[name].get_editor_property("scene_texture_id")
        if actual != expected or nodes[name].get_editor_property("filtered") is not False:
            raise RuntimeError("VisibleHair scene binding/filter readback mismatch: " + name)
        texture_ids[name] = str(actual)
    return {"code_normalized_utf8_sha256": hashlib.sha256(actual_code.encode("utf-8")).hexdigest(),
            "scene_textures_actual": texture_ids, "all_scene_textures_unfiltered": True,
            "uv_code_actual": str(uv.get_editor_property("code")),
            "readback_source": "native_in_memory_expression_properties_after_recompile_and_after_save",
            "independent_deserialize_verified": False}


'''
    author = replace_once(author, 'def author():\n', helper + 'def author():\n')
    author = replace_once(author, '    connect_scene_buffer_uv(library, expression, nodes)\n',
                          '    uv = connect_scene_buffer_uv(library, expression, nodes)\n')
    author = replace_once(author, '    trace("readback_properties_and_scalars")\n',
                          '    generated_readback = readback_visible_hair_graph(composite, uv, nodes, scene_inputs, code)\n    trace("readback_properties_and_scalars")\n')
    author = replace_once(author, '    trace("saved_source_file_verified")\n',
                          '    if readback_visible_hair_graph(composite, uv, nodes, scene_inputs, code) != generated_readback:\n        raise RuntimeError("VisibleHair graph drift after save")\n    trace("saved_source_file_verified")\n')
    author = replace_once(author, '        "material_properties_readback_verified": True,\n',
                          '        "material_properties_readback_verified": True,\n        "visible_hair_graph_readback": generated_readback,\n')
    write_new('author_material_visible_hair.py', author)

    build = (ROOT / 'tools/thermal-material/build_material.ps1').read_text(encoding='utf-8')
    build = replace_once(build, '$projectDir = [IO.Path]::GetFullPath($PSScriptRoot)',
                         "$projectDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../tools/thermal-material'))")
    build = replace_once(build, "$authorPath = Join-Path $projectDir 'author_material.py'",
                         "$authorPath = Join-Path $PSScriptRoot 'author_material_visible_hair.py'")
    write_new('build_visible_hair.ps1', build)

    sources = [ROOT / 'tools/thermal-material/author_material.py', ROOT / 'tools/thermal-material/build_material.ps1',
               before / 'backup_sdk_sources.py', Path(__file__)]
    outputs = [HERE / name for name in ('author_material_visible_hair.py', 'build_visible_hair.ps1', 'backup_sdk_sources.py')]
    write_new('DERIVATIVE_SOURCE_PINS.json', json.dumps({
        'state': 'new_folder_derivatives_prepared_no_SDK_execution',
        'source_sha256': {path.relative_to(ROOT).as_posix(): sha(path) for path in sources + outputs},
        'changes': ['Backup current7b48/409ad lineage and namespace; new destination only.',
                    'Author tools ROOT preserved; source script itself lives in new folder and has fresh script hash.',
                    'Native expression code/UV/actual10texture IDs/unfiltered readback after recompile and save; no serialized reload claim.',
                    'Build wrapper only tools ROOT and author script path rebound; existing strict namespace/source/token/properties checks preserved.'],
        'SDK_executed': False, 'target_writes': 0}, indent=2) + '\n')
    print('Prepared3source derivatives; no SDK execution')

if __name__ == '__main__':
    main()
