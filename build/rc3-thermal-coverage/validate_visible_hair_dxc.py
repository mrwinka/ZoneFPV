"""Standalone compiler check only; no SDK, cook, status or target writes."""
import ast
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import re
import subprocess

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
SHADER = ROOT / 'tools/thermal-material/thermal_composite.hlsl'
VALIDATOR = ROOT / 'tools/thermal-material/validate_numeric.py'
DXC = Path('C:/Program Files (x86)/Windows Kits/10/bin/10.0.26100.0/x64/dxc.exe')
EXPECTED_SHADER = 'df494ab94a940fda2319803b763899d7339a7f4f6c6352c3898b30eff7bfe279'
EXPECTED_DXC = '854d5f29dbbe25b584942855e65d673db3164f7f68e20fb784be9cd747d14814'

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def rel(path):
    return path.relative_to(ROOT).as_posix()

def main():
    assert sha(SHADER) == EXPECTED_SHADER, 'frozen shader drift'
    assert sha(DXC) == EXPECTED_DXC, 'compiler drift'
    paths = {name: HERE / name for name in (
        'hair-thermal-wrapper.hlsl', 'hair-thermal-wrapper.dxil',
        'hair-dxc.log', 'hair-thermal-wrapper.dxil.txt', 'VISIBLE_HAIR_DXC.json')}
    assert all(not path.exists() for path in paths.values()), 'refuse overwrite'
    tree = ast.parse(VALIDATOR.read_text(encoding='utf-8'))
    function = next(n for n in tree.body if isinstance(n, ast.FunctionDef) and n.name == 'validate')
    literals = {}
    for node in ast.walk(function):
        if isinstance(node, ast.Assign) and len(node.targets) == 1 and isinstance(node.targets[0], ast.Name):
            if node.targets[0].id in ('prefix', 'suffix'):
                literals[node.targets[0].id] = ast.literal_eval(node.value)
    assert set(literals) == {'prefix', 'suffix'}
    wrapper = paths['hair-thermal-wrapper.hlsl']
    wrapper.write_text(literals['prefix'] + SHADER.read_text(encoding='utf-8') + literals['suffix'], encoding='utf-8')
    arguments = [str(DXC), '-T', 'ps_6_0', '-E', 'Main', '-HV', '2021',
                 '-Ges', '-WX', '-O3', '-Fo', str(paths['hair-thermal-wrapper.dxil']), str(wrapper)]
    run = subprocess.run(arguments, capture_output=True, text=True, timeout=60,
                         creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0))
    paths['hair-dxc.log'].write_text(run.stdout + run.stderr, encoding='utf-8')
    assert run.returncode == 0 and paths['hair-thermal-wrapper.dxil'].is_file(), 'DXC compile failed'
    dump = subprocess.run([str(DXC), '-dumpbin', str(paths['hair-thermal-wrapper.dxil'])],
                          capture_output=True, text=True, timeout=60,
                          creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0))
    assert dump.returncode == 0, 'DXC disassembly failed'
    paths['hair-thermal-wrapper.dxil.txt'].write_text(dump.stdout, encoding='utf-8')
    finite_markers = dump.stdout.count('; IsFinite(value)')
    casts = len(re.findall(r'\bfptosi\b', dump.stdout))
    assert finite_markers >= 5 and casts > 0, 'expected compiled guard markers missing'
    assert sha(SHADER) == EXPECTED_SHADER, 'source changed during compile'
    report = {
        'schema': 1, 'state': 'standalone_dxc_passed',
        'utc': datetime.now(timezone.utc).isoformat(), 'exit_code': run.returncode,
        'source_sha256': {rel(SHADER): sha(SHADER), rel(VALIDATOR): sha(VALIDATOR), rel(Path(__file__)): sha(Path(__file__))},
        'compiler': {'path': str(DXC), 'sha256': sha(DXC)}, 'arguments': arguments,
        'artifact_sha256': {rel(path): sha(path) for name, path in paths.items() if name != 'VISIBLE_HAIR_DXC.json'},
        'dxil_bytes': paths['hair-thermal-wrapper.dxil'].stat().st_size,
        'static_inspection': {'isfinite_markers': finite_markers, 'float_to_int_casts': casts,
                              'formal_guard_dominance_proved': False},
        'ue_material_compile_verified': False, 'SDK_launched': False,
        'cook_launched': False, 'game_launched': False, 'installed': False,
        'limitation': 'Standalone DXC validates HLSL syntax/target compilation only; UE material translation, actual GBuffer permutation and GPU output require separate author/cook/live evidence.'}
    paths['VISIBLE_HAIR_DXC.json'].write_text(json.dumps(report, indent=2) + '\n', encoding='utf-8')
    print(json.dumps({'state': report['state'], 'report_sha256': sha(paths['VISIBLE_HAIR_DXC.json']),
                      'isfinite_markers': finite_markers, 'dxil_bytes': report['dxil_bytes']}))

if __name__ == '__main__':
    main()
