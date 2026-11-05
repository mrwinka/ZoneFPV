"""Prepare fixed author plan; run needs exact reviewed plan SHA. No auto retry."""
from datetime import datetime, timezone
import hashlib
import importlib.util
import json
from pathlib import Path
import re
import shutil
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
SDK = Path('D:/EpicGames/STALKER2ZoneKit')
PWSH = Path('C:/Users/blowfish/.cache/codex-runtimes/codex-primary-runtime/dependencies/native/powershell/pwsh.exe')
PLAN = HERE / 'visible-hair-author-plan.json'
ATTEMPT = HERE / 'author-attempt'
SHADER_SHA = 'df494ab94a940fda2319803b763899d7339a7f4f6c6352c3898b30eff7bfe279'
CODE_SHA = '26fc44b80d2a43163b9c2f1fe104394365e8ba850e509bf5417ca28fd899c1a4'
BASE = ROOT / 'build/rc3-thermal-area-ready/LOCAL_INSTALL.json'
BASE_SHA = '7b48a5e6222e0c2e51f6febeb334642f9c08afaa195fa430738af3a43111d884'
OWNER = ROOT / 'build/rc3-signed-depth-diagnostic/ASSET_OWNER_INSTALL.json'
OWNER_SHA = '409ad105da2a7d75aa82ac89adebcea79c2a2e404231c46ce7b38bebec3138a5'
PP = SDK / 'Stalker2/Mods/ZoneFPVThermal/Content/Thermal/M_PP_ThermalStencilComposite.uasset'

def sha(path):
    with Path(path).open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()

def read(path):
    return json.loads(Path(path).read_text(encoding='utf-8-sig'))

def load_job():
    spec = importlib.util.spec_from_file_location('visible_hair_owned_job', HERE / 'owned_sdk_job.py')
    module = importlib.util.module_from_spec(spec); spec.loader.exec_module(module)
    return module

def write_new(path, value):
    load_job().safe(path, absent=True)
    with path.open('x', encoding='utf-8') as stream:
        json.dump(value, stream, indent=2); stream.write('\n')

def command():
    return [str(PWSH), '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File',
            str(HERE / 'build_visible_hair.ps1'), '-EngineRoot', str(SDK),
            '-EditorExecutable', str(SDK / 'Stalker2/Binaries/Win64/Stalker2ModEditor-Win64-Shipping-Cmd.exe'),
            '-ProjectPath', str(SDK / 'Stalker2/Stalker2.uproject'), '-PackageRoot', '/ZoneFPVThermal/Thermal',
            '-OfficialModReceipt', str(ROOT / 'build/rc3-night/official-mod-creation.json'), '-AuthorOnly', '-AuthorNullRHI']

def before():
    if sha(BASE) != BASE_SHA or sha(OWNER) != OWNER_SHA:
        raise RuntimeError('Current runtime/asset owner changed')
    runtime, owner = read(BASE), read(OWNER)
    if (runtime.get('state') != 'thermal_area_ready_runtime_installed_unverified_in_game'
            or runtime.get('verified_runtime_files') != 134 or len(runtime['runtime_hashes']) != 134
            or runtime.get('asset_owner_receipt_sha256') != OWNER_SHA
            or runtime.get('assets') != owner.get('assets') or runtime.get('mount_binding') != owner.get('mount_binding')):
        raise RuntimeError('Current134runtime/separate asset lineage invalid')
    snapshot = read(HERE / 'SDK_SOURCE_BACKUP.json')
    if (snapshot['state'] != 'verified_five_source_backup_before_visible_hair_author'
            or snapshot['baseline_sha256'] != BASE_SHA or snapshot['asset_owner_sha256'] != OWNER_SHA
            or len(snapshot['files']) != 9):
        raise RuntimeError('Current9file source backup required')
    job = load_job()
    for row in snapshot['files']:
        for path in (Path(row['source']), Path(row['backup'])):
            job.safe(path)
            if sha(path) != row['sha256']:
                raise RuntimeError('Source/backup changed before author: ' + str(path))
    if sha(ROOT / 'tools/thermal-material/thermal_composite.hlsl') != SHADER_SHA:
        raise RuntimeError('Reviewed candidate shader changed')
    return snapshot

def verify(plan):
    if plan.get('state') != 'visible_hair_author_prepared_not_launched' or plan['command'] != command() or plan['deadline_seconds'] != 900:
        raise RuntimeError('Exact author command/deadline changed')
    if plan['driver_sha256'] != sha(Path(__file__)) or plan['baseline_sha256'] != BASE_SHA or plan['asset_owner_sha256'] != OWNER_SHA:
        raise RuntimeError('Author plan lineage changed')
    job = load_job()
    for row in plan['pins']:
        path = job.safe(Path(row['path']))
        if path.stat().st_size != row['bytes'] or sha(path) != row['sha256']:
            raise RuntimeError('Frozen author input changed: ' + str(path))
    before()

def prepare():
    snapshot = before()
    job = load_job()
    paths = [Path(__file__), PWSH, BASE, OWNER, HERE / 'owned_sdk_job.py', HERE / 'build_visible_hair.ps1',
             HERE / 'author_material_visible_hair.py', HERE / 'SDK_SOURCE_BACKUP.json',
             HERE / 'VISIBLE_HAIR_FINAL_SOURCE_HANDOFF.json', HERE / 'VISIBLE_HAIR_ROOT_REVIEW.json',
             ROOT / 'build/rc3-game-feature-data/run_cook4_once.py',
             ROOT / 'tools/thermal-material/thermal_composite.hlsl', ROOT / 'tools/thermal-material/asset_discovery.py',
             ROOT / 'tools/thermal-material/mod_namespace.py', ROOT / 'build/rc3-night/official-mod-creation.json',
             SDK / 'Stalker2/Binaries/Win64/Stalker2ModEditor-Win64-Shipping-Cmd.exe', SDK / 'Stalker2/Stalker2.uproject',
             SDK / 'Engine/Build/Build.version', SDK / 'Engine/Plugins/Experimental/PythonScriptPlugin/PythonScriptPlugin.uplugin',
             SDK / 'Engine/Plugins/Editor/EditorScriptingUtilities/EditorScriptingUtilities.uplugin',
             SDK / 'Stalker2/Config/DefaultEngine.ini', SDK / 'Stalker2/Config/Custom/ModCookNewContent/DefaultGame.ini']
    paths += [Path(row[key]) for row in snapshot['files'] for key in ('source', 'backup')]
    pins = []
    for path in sorted(set(paths)):
        job.safe(path)
        pins.append({'path': str(path), 'bytes': path.stat().st_size, 'sha256': sha(path)})
    plan = {'schema': 1, 'state': 'visible_hair_author_prepared_not_launched', 'driver_sha256': sha(Path(__file__)),
            'baseline_sha256': BASE_SHA, 'asset_owner_sha256': OWNER_SHA, 'command': command(),
            'cwd': str(ROOT), 'deadline_seconds': 900, 'pins': pins,
            'hlsl_sha256': SHADER_SHA, 'expected_code_normalized_utf8_sha256': CODE_SHA,
            'scope': 'One hidden owned AuthorOnly NullRHI for existing private stencilPP; no encoder/cook/game/installation.',
            'wrapper': {'kill_on_job_close': True, 'assign_suspended_before_resume': True,
                        'no_name_or_PID_reopen': True, 'no_automatic_retry': True}, 'launched': False}
    verify(plan); write_new(PLAN, plan)
    print(json.dumps({'plan': str(PLAN), 'sha256': sha(PLAN), 'pins': len(pins)}))

def run(plan_sha):
    if not re.fullmatch('[0-9a-f]{64}', plan_sha) or sha(PLAN) != plan_sha:
        raise RuntimeError('Exact reviewed author plan SHA required')
    plan = read(PLAN); verify(plan)
    # Reuse existing read-only closed-process guard; it never stops a process.
    old = ROOT / 'build/rc3-game-feature-data/run_cook4_once.py'
    spec = importlib.util.spec_from_file_location('visible_hair_closed_guard', old)
    guard = importlib.util.module_from_spec(spec); spec.loader.exec_module(guard); guard.closed()
    job = load_job(); job.safe(ATTEMPT, absent=True); ATTEMPT.mkdir()
    write_new(ATTEMPT / 'AUTHOR_INTENT.json', {'state': 'author_authorized_exact_plan_before_child',
              'utc': datetime.now(timezone.utc).isoformat(), 'plan_sha256': plan_sha,
              'command': plan['command'], 'deadline_seconds': 900, 'automatic_retry': False})
    result = job.run_owned(plan['command'], ROOT, ATTEMPT / 'stdout.log', ATTEMPT / 'owned-job.json', 900, sha(PWSH))
    if result['state'] != 'owned_job_completed' or result['exit_code'] != 0 or result['job_active_on_completion'] != 0:
        raise RuntimeError('Author owned job did not complete cleanly')
    author_path = ROOT / 'tools/thermal-material/Saved/thermal-authoring.json'
    build_path = ROOT / 'tools/thermal-material/Saved/thermal-build.json'
    authored, build = read(author_path), read(build_path)
    token = authored.get('build_token', '')
    if (authored.get('state') != 'editor_asset_authored' or build.get('state') != 'editor_asset_authored'
            or not re.fullmatch('[0-9a-f]{32}', token) or token != build.get('build_token')
            or authored.get('hlsl_sha256') != SHADER_SHA or build.get('hlsl_sha256') != SHADER_SHA
            or authored.get('author_script_sha256') != sha(HERE / 'author_material_visible_hair.py')
            or build.get('build_script_sha256') != sha(HERE / 'build_visible_hair.ps1')
            or authored.get('source_material_sha256') != sha(PP) or build.get('source_material_sha256') != sha(PP)
            or build.get('author_exit_code') != 0 or authored.get('rendering_contract') != 'original-material-temperature/6'
            or build.get('ue_cook_succeeded') is not False or authored.get('ue_material_compile_verified') is not False):
        raise RuntimeError('Fresh successful author receipt closure failed')
    actual = authored.get('visible_hair_graph_readback', {})
    if (actual.get('code_normalized_utf8_sha256') != CODE_SHA
            or actual.get('scene_textures_actual') != authored.get('scene_textures')
            or actual.get('all_scene_textures_unfiltered') is not True
            or actual.get('uv_code_actual') != 'return ViewportUVToSceneTextureUV(GetViewportUV(Parameters), 26);'
            or actual.get('independent_deserialize_verified') is not False):
        raise RuntimeError('Fresh native expression readback closure failed')
    changes = []
    for row in read(HERE / 'SDK_SOURCE_BACKUP.json')['files']:
        source = Path(row['source'])
        if sha(Path(row['backup'])) != row['sha256']:
            raise RuntimeError('Backup changed')
        if source == PP:
            if sha(source) == row['sha256']:
                raise RuntimeError('SourcePP was not freshly changed')
            changes.append(str(source))
        elif source.suffix in ('.uasset', '.uplugin') or source.name == 'asset-ownership.json':
            if sha(source) != row['sha256']:
                raise RuntimeError('Other private source/descriptor/ledger changed')
    for row in plan['pins']:
        source = Path(row['path'])
        if source in (PP, author_path, build_path):
            continue
        if sha(source) != row['sha256']:
            raise RuntimeError('Protected author input changed: ' + str(source))
    log = Path(build['author_log']); job.safe(log)
    for source in (author_path, build_path, log):
        shutil.copy2(source, ATTEMPT / source.name)
        if sha(source) != sha(ATTEMPT / source.name):
            raise RuntimeError('Fresh author evidence copy mismatch')
    write_new(ATTEMPT / 'AUTHOR_RUN.json', {'state': 'visible_hair_source_authored_not_cooked',
              'plan_sha256': plan_sha, 'build_token': token, 'hlsl_sha256': SHADER_SHA,
              'source_material_sha256': sha(PP), 'changed_private_source_paths': changes,
              'protected_inputs_unchanged': True, 'author_receipt_sha256': sha(author_path),
              'build_receipt_sha256': sha(build_path), 'owned_job_sha256': sha(ATTEMPT / 'owned-job.json'),
              'native_expression_readback': actual, 'ue_material_compile_verified': False,
              'ue_cook_succeeded': False, 'installed': False})
    print(json.dumps({'state': 'visible_hair_source_authored_not_cooked', 'build_token': token,
                      'receipt_sha256': sha(ATTEMPT / 'AUTHOR_RUN.json')}))

if __name__ == '__main__':
    if not __debug__ or len(sys.argv) < 2:
        raise RuntimeError('Explicit prepare or run SHA required')
    if sys.argv[1:] == ['prepare']:
        prepare()
    elif len(sys.argv) == 3 and sys.argv[1] == 'run':
        run(sys.argv[2])
    else:
        raise RuntimeError('Explicit prepare or run SHA required')
