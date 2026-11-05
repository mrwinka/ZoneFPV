"""Workspace-only two-flag pak derivation; never edit SDK source or install a mod."""
from pathlib import Path
from datetime import datetime, timezone
import hashlib
import json
import os
import re
import shutil
import stat
import subprocess
import sys

if not __debug__:
    raise RuntimeError('Normal Python required')
ROOT = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent
SDK = Path('D:/EpicGames/STALKER2ZoneKit')
MOD = SDK / 'Stalker2/Mods/ZoneFPVThermal'
COOKED = SDK / 'Stalker2/SavedMods/Cooked/ZoneFPVThermal/Windows/NewContent/Windows/Stalker2/Mods/ZoneFPVThermal'
STAGED = SDK / 'Stalker2/SavedMods/Staged/ZoneFPVThermal/Windows/NewContent/Windows/Stalker2/Mods/ZoneFPVThermal/Content/Paks/Windows'
BASE = 'ZoneFPVThermalStalker2-Windows-NewContent'
VIRTUAL = '../../../Stalker2/Mods/ZoneFPVThermal/'
TOOL = SDK / 'Engine/Binaries/Win64/UnrealPak.exe'
PLAN = ROOT / 'build/rc3-owner-route-fix/runtime-package-metadata-plan.json'
EXPECTED_PLAN = '8d6ba9e29d7c0f40799410ed860963fed3c51cb5e38f1795ae6ab6e29e35b3de'
INPUTS = {
    MOD / 'ZoneFPVThermal.uplugin': 'c90721f8d005c61d559c1e2ec13fef37c62ca24bf5e5bd4ac275f8074f50902e',
    COOKED / 'AssetRegistry.bin': '0dc833fae28c2f03820118aadb5a835b5b588d5bd55f3ae2f302a780268ad26d',
    STAGED / (BASE + '.pak'): '4728e4e31c840a91978d59801dcc3cd35bbfbdff96b1cb79a32c267045419451',
    STAGED / (BASE + '.utoc'): 'd84396e9eb4d1598c64144cfaa38d4a6e2ac51aac1ae08ac97166ae2c4bd2b90',
    STAGED / (BASE + '.ucas'): '3cd048ca35f920b918482a85050475a8c21f6810b3fa45073cda4a5662040265',
    TOOL: '6e49fbbd2061858cdf43486033c07bde4826c472be9a63ae540c685ea547ee97',
    PLAN: EXPECTED_PLAN,
}


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def no_alias(path):
    for p in (Path(path), *Path(path).parents):
        try:
            s = p.lstat()
        except FileNotFoundError:
            continue
        assert not stat.S_ISLNK(s.st_mode) and not (getattr(s, 'st_file_attributes', 0) & 0x400), str(p)


def owned(path):
    no_alias(path)
    assert Path(path).absolute().is_relative_to(HERE), str(path)
    return Path(path)


def frozen_inputs():
    for path, digest in INPUTS.items():
        no_alias(path)
        assert path.is_file() and sha(path) == digest, str(path)


def write_new(path, data):
    with owned(path).open('xb') as stream:
        stream.write(data)


def verify_listing(text):
    mounts = re.findall(r'Listing [^\r\n]+ with mount point "([^"]+)"', text)
    entries = re.findall(r'LogPakFile: Display: "([^"]+)" offset:', text)
    counts = re.findall(r'LogPakFile: Display: (\d+) files \(', text)
    assert mounts == [VIRTUAL], 'Wrong/missing/duplicate virtual mount'
    assert len(entries) == len(set(entries)) == 2
    assert set(entries) == {'AssetRegistry.bin', 'ZoneFPVThermal.uplugin'}
    assert counts == ['2'], 'Wrong/missing/duplicate pak file count'


def prepare():
    frozen_inputs()
    work = owned(HERE / 'candidate')
    work.mkdir(exist_ok=False)
    inputs = owned(work / 'inputs'); inputs.mkdir()
    containers = owned(work / 'containers'); containers.mkdir()
    original = json.loads((MOD / 'ZoneFPVThermal.uplugin').read_text(encoding='utf-8-sig'))
    assert 'Mod' not in original and 'ExplicitlyLoaded' not in original
    derived = {**original, 'Mod': True, 'ExplicitlyLoaded': True}
    assert {k: v for k, v in derived.items() if k not in {'Mod', 'ExplicitlyLoaded'}} == original
    assert original['CanContainContent'] is True and original['FriendlyName'] == 'ZoneFPVThermal'
    write_new(inputs / 'parent-descriptor.json', (MOD / 'ZoneFPVThermal.uplugin').read_bytes())
    write_new(inputs / 'ZoneFPVThermal.uplugin', (json.dumps(derived, indent=2) + '\n').encode())
    write_new(inputs / 'AssetRegistry.bin', (COOKED / 'AssetRegistry.bin').read_bytes())
    response = ''.join(f'"{inputs / name}" "{VIRTUAL + name}" -compress\n'
                       for name in ['ZoneFPVThermal.uplugin', 'AssetRegistry.bin'])
    write_new(work / 'PakList.txt', response.encode('utf-8'))
    for ext in ['utoc', 'ucas']:
        write_new(containers / (BASE + '.' + ext), (STAGED / (BASE + '.' + ext)).read_bytes())
    frozen_inputs()
    files = {p.relative_to(HERE).as_posix(): sha(p) for p in sorted(work.rglob('*')) if p.is_file()}
    receipt = {'state': 'workspace_candidate_inputs_prepared_not_built_or_installed',
               'created_utc': datetime.now(timezone.utc).isoformat(), 'script_sha256': sha(Path(__file__)),
               'parent_plan_sha256': EXPECTED_PLAN, 'source_inputs_sha256': {str(p): h for p, h in INPUTS.items()},
               'workspace_inputs_sha256': files, 'descriptor_delta': {'Mod': True, 'ExplicitlyLoaded': True},
               'sdk_files_changed': False, 'cooked_assets_changed': False, 'game_installed': False,
               'game_feature_activation_verified': False, 'shader_resources_ready': False}
    write_new(HERE / 'PREPARED.json', (json.dumps(receipt, indent=2) + '\n').encode())
    print('PASS exact two-flag workspace inputs prepared; SDK source/cook/stage unchanged')


def build():
    frozen_inputs()
    prepared_path = HERE / 'PREPARED.json'
    prepared = json.loads(prepared_path.read_text())
    review = json.loads((HERE / 'package-independent-review.json').read_text())
    assert review['state'] == 'closed_no_remaining_material_finding'
    assert review['script_sha256'] == prepared['script_sha256'] == sha(Path(__file__))
    assert review['prepared_receipt_sha256'] == sha(prepared_path)
    for rel, digest in prepared['workspace_inputs_sha256'].items():
        assert sha(owned(HERE / rel)) == digest
    candidate = owned(HERE / 'candidate/containers' / (BASE + '.pak'))
    assert not candidate.exists() and not (HERE / 'BUILT.json').exists()
    assert not owned(HERE / 'candidate/extracted').exists(), 'Prior extraction destination must not be overwritten'
    commands = [
        [str(TOOL), str(candidate), '-Create=' + str(HERE / 'candidate/PakList.txt')],
        [str(TOOL), str(candidate), '-List'],
        [str(TOOL), str(candidate), '-Test'],
        [str(TOOL), str(candidate), '-Extract', str(owned(HERE / 'candidate/extracted'))],
    ]
    runs = []
    for index, command in enumerate(commands):
        log = owned(HERE / f'unrealpak-{index}.log')
        console = owned(HERE / f'unrealpak-{index}-console.log')
        assert not log.exists() and not console.exists()
        command += ['-unattended', '-UTF8Output', '-abslog=' + str(log)]
        with console.open('xb') as stream:
            run = subprocess.run(command, stdout=stream, stderr=subprocess.STDOUT, timeout=60,
                                 creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0))
        runs.append({'argv': command, 'exit_code': run.returncode, 'console_sha256': sha(console),
                     'log_sha256': sha(log) if log.is_file() else None})
        assert run.returncode == 0, f'UnrealPak operation {index} failed; retain evidence, no automatic retry'
        if index == 1:
            verify_listing(console.read_text(encoding='utf-8-sig', errors='strict'))
    extracted = owned(HERE / 'candidate/extracted')
    extracted_files = [p for p in extracted.rglob('*') if p.is_file()]
    actual = {p.name: p for p in extracted_files}
    assert len(extracted_files) == 2 and len(list(extracted.rglob('*'))) <= 16
    assert set(actual) == {'ZoneFPVThermal.uplugin', 'AssetRegistry.bin'}
    for name, path in actual.items():
        no_alias(path)
        assert sha(path) == sha(HERE / 'candidate/inputs' / name), name
    frozen_inputs()
    containers = {p.name: sha(p) for p in candidate.parent.iterdir() if p.is_file()}
    assert set(containers) == {BASE + ext for ext in ['.pak', '.utoc', '.ucas']}
    for ext in ['utoc', 'ucas']:
        assert containers[BASE + '.' + ext] == INPUTS[STAGED / (BASE + '.' + ext)]
    receipt = {'state': 'workspace_derived_metadata_pak_built_tested_extracted_not_installed',
               'created_utc': datetime.now(timezone.utc).isoformat(), 'script_sha256': sha(Path(__file__)),
               'prepared_receipt_sha256': sha(prepared_path), 'review_sha256': sha(HERE / 'package-independent-review.json'),
               'containers_sha256': containers, 'tool_runs': runs,
               'sdk_files_changed': False, 'cooked_assets_changed': False, 'game_installed': False,
               'game_feature_activation_verified': False, 'shader_resources_ready': False,
               'limits': ['Finite metadata gates proved offline only; GameFeatureData activation/rollback remains unproven.',
                          'No game mount, exact asset loads, shader resources, GC, thermal view or FPS verification.']}
    write_new(HERE / 'BUILT.json', (json.dumps(receipt, indent=2) + '\n').encode())
    print('PASS derived pak create/list/test/extract; immutable IoStore and SDK provenance preserved; no installation')


if __name__ == '__main__':
    assert len(sys.argv) == 2 and sys.argv[1] in {'prepare', 'build'}
    (prepare if sys.argv[1] == 'prepare' else build)()
