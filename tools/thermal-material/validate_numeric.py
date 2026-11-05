"""Run CPU contract tests and standalone DXC; never launches UE, SDK or game."""
import argparse
import hashlib
import importlib.util
import json
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parent
SAVED = ROOT / 'Saved' / 'Validation'
AUDIT = ROOT / 'numeric_audit.json'


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def write_json(path, value):
    path.write_text(json.dumps(value, indent=2) + '\n', encoding='utf-8')


def validate(dxc):
    SAVED.mkdir(parents=True, exist_ok=True)
    shader = ROOT / 'thermal_composite.hlsl'
    result = {'schema': 1, 'state': 'validation_running', 'hlsl_sha256': sha(shader),
              'cpu_tests_passed': False, 'standalone_dxc_passed': False,
              'ue_editor_executed': False, 'ue_material_compile_verified': False,
              'ue_cook_succeeded': False, 'game_compatibility_verified': False,
              'live_pixel_validation': False, 'installed': False}
    write_json(AUDIT, result)
    tests = subprocess.run([sys.executable, '-m', 'unittest', 'discover', '-s', str(ROOT / 'tests'), '-v'],
                           capture_output=True, text=True)
    log = tests.stdout + tests.stderr
    (SAVED / 'cpu-tests.log').write_text(log, encoding='utf-8')
    if tests.returncode:
        result.update(state='cpu_validation_failed', error='CPU contract tests failed; see Saved/Validation/cpu-tests.log')
        write_json(AUDIT, result)
        raise RuntimeError(result['error'])
    result['cpu_tests_passed'] = True
    result['python_tests_passed'] = int(re.search(r'Ran (\d+) tests?', log)[1])
    result['python_numeric_tests_passed'] = len(re.findall(r'^test_.*\(test_shader_numeric\.',log,re.MULTILINE))
    wrapper = SAVED / 'thermal_wrapper.hlsl'
    prefix = '''cbuffer ValidationInputs : register(b0)
{
    float4 InputSceneColor;
    float4 InputWorldNormal;
    float4 InputSceneDepth;
    float4 InputCustomDepth;
    float4 InputCustomStencil;
    float4 InputSurfaceBaseColor;
    float4 InputSurfaceRoughness;
    float4 InputSurfaceMetallic;
    float4 InputSurfaceAO;
    float4 InputSurfaceModel;
    float4 InputCameraVector;
    float4 InputModeStencilVolume;
    float4 InputWorldLevels;
};
float3 Composite(float4 SceneColor, float4 WorldNormal,
    float4 SceneDepth, float4 CustomDepth, float4 CustomStencil,
    float4 SurfaceBaseColor, float4 SurfaceRoughness, float4 SurfaceMetallic,
    float4 SurfaceAO, float4 SurfaceModel,
    float3 CameraVector, float ThermalMode, float StencilID, float VolumeStrength,
    float WorldFloor, float WorldCeiling)
{
'''
    suffix = '''
}
float4 Main() : SV_Target0
{
    return float4(Composite(InputSceneColor, InputWorldNormal,
        InputSceneDepth, InputCustomDepth, InputCustomStencil,
        InputSurfaceBaseColor, InputSurfaceRoughness, InputSurfaceMetallic, InputSurfaceAO, InputSurfaceModel,
        InputCameraVector.xyz,
        InputModeStencilVolume.x, InputModeStencilVolume.y, InputModeStencilVolume.z,
        InputWorldLevels.x, InputWorldLevels.y),1);
}
'''
    wrapper.write_text(prefix + shader.read_text(encoding='utf-8') + suffix, encoding='utf-8')
    output = SAVED / 'thermal_wrapper.dxil.pending'
    args = [str(dxc), '-T', 'ps_6_0', '-E', 'Main', '-HV', '2021', '-Ges', '-WX', '-O3',
            '-Fo', str(output), str(wrapper)]
    compiled = subprocess.run(args, capture_output=True, text=True)
    (SAVED / 'dxc.log').write_text(compiled.stdout + compiled.stderr, encoding='utf-8')
    if compiled.returncode or not output.is_file():
        result.update(state='standalone_dxc_failed', dxc_exit_code=compiled.returncode,
                      error='Standalone DXC failed; see Saved/Validation/dxc.log')
        write_json(AUDIT, result)
        raise RuntimeError(result['error'])
    dxil = SAVED / 'thermal_wrapper.dxil'
    output.replace(dxil)
    dump = subprocess.run([str(dxc), '-dumpbin', str(dxil)], capture_output=True, text=True)
    if dump.returncode:
        raise RuntimeError('DXC disassembly failed')
    (SAVED / 'thermal_wrapper.dxil.txt').write_text(dump.stdout, encoding='utf-8')
    casts = [match.start() for match in re.finditer(r'\bfptosi\b', dump.stdout)]
    finite_count = dump.stdout.count('; IsFinite(value)')
    # Actual compiled markers are recorded, not mistaken for a formal SSA
    # dominance proof. Source finite/range gates are checked by the CPU suite.
    if finite_count < 5 or not casts:
        raise RuntimeError('Compiled finite/cast markers unexpectedly absent')
    spec = importlib.util.spec_from_file_location('numeric_report_reference', ROOT / 'numeric_reference.py')
    ref = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(ref)
    contract_spec = importlib.util.spec_from_file_location('numeric_source_contracts', ROOT / 'tests' / 'test_shader_numeric.py')
    contracts = importlib.util.module_from_spec(contract_spec)
    contract_spec.loader.exec_module(contracts)
    result.update({
        'state': 'cpu_contract_and_standalone_dxc_passed', 'standalone_dxc_passed': True,
        'dxc_exit_code': compiled.returncode, 'dxc': str(dxc), 'dxc_sha256': sha(dxc),
        'dxc_arguments': args, 'wrapper_sha256': sha(wrapper), 'dxil_sha256': sha(dxil),
        'dxil_bytes': dxil.stat().st_size,
        'dxil_static_inspection': {'isfinite_markers':finite_count,'float_to_int_casts':len(casts),
            'formal_guard_dominance_proved':False,'evidence':'Saved/Validation/thermal_wrapper.dxil.txt'},
        'source_sha256': {name: sha(ROOT/name) for name in ('thermal_composite.hlsl','numeric_reference.py',
            'validate_numeric.py','tests/test_shader_numeric.py','author_material.py','tests/test_authoring_graph.py')},
        'source_contract_checks': {'contracts':list(contracts.SOURCE_CONTRACTS),
            'mutations_rejected':list(contracts.SOURCE_CONTRACT_MUTATIONS),'executes_shader':False},
        'material_model': {'contract':'original-material-temperature/6','per_pixel_inputs':
            ['BaseColor','Roughness','Metallic','MaterialAO','ShadingModelID','WorldNormal'],
            'temperature_is_art_directed':True,'constant_inter_tier_order_claimed':False,
            'white_black_complement_checked':True},
        'depth_tolerance':[{'scene_depth_cm':d,'maximum_accepted_rear_gap_cm_analytic':(.25+d*.00001)/(1-.00001)}
            for d in (100,1000,10000,100000,1000000)],
        'limitations':['CPU references and source regression checks do not execute the shader.',
            'Standalone DXC is not UE material translation or actual game GBuffer availability.',
            'Actual full silhouettes, visual quality, heat-source coverage, latency and FPS remain unverified.',
            'Foreign visible geometry reusing tags241..244 can collide; depth tolerance is not absolute wall exclusion.',
            'Material cues approximate apparent temperature. Color palettes need not be monotone in luminance.']})
    write_json(AUDIT, result)
    for filename in ('status.json', 'integration_audit.json'):
        path = ROOT / filename
        prior = json.loads(path.read_text(encoding='utf-8-sig'))
        prior['numeric_contract_audit'] = 'numeric_audit.json'
        if filename == 'status.json':
            prior['guard_validation']['python_total_tests_passed'] = result['python_tests_passed']
            prior['guard_validation']['python_numeric_contract_cases_passed'] = result['python_numeric_tests_passed']
            prior['standalone_hlsl_validation'].update({
                'hlsl_sha256': result['hlsl_sha256'], 'wrapper_sha256': result['wrapper_sha256'],
                'dxil_sha256': result['dxil_sha256'], 'dxil_bytes': result['dxil_bytes'],
                'passed': True, 'unreal_material_compile_verified': False})
        else:
            prior['analyzed_source_sha256']['tools/thermal-material/thermal_composite.hlsl'] = result['hlsl_sha256']
            prior['material_contract']['invalid_uniform_behavior'] = 'Exact input SceneColor passthrough for nonfinite controls.'
            prior['material_contract']['visibility_tolerance_residual'] = 'A rear surface within the numeric depth tolerance can pass; see numeric_audit.json analytic boundaries.'
        write_json(path, prior)
    print(json.dumps({'state': result['state'], 'python_tests_passed': result['python_tests_passed'],
                      'hlsl_sha256': result['hlsl_sha256'], 'dxil_sha256': result['dxil_sha256'],
                      'ue_editor_executed': False}))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--dxc', type=Path, required=True, help='Explicit installed DXC executable')
    args = parser.parse_args()
    if not args.dxc.is_file():
        parser.error('DXC executable is absent')
    validate(args.dxc.resolve())
