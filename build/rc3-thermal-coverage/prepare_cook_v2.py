"""Preserve failed V1; prepare unique copied cmd/new attempt, no SDK launch."""
from pathlib import Path
import hashlib
import json
import shutil

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
SYSTEM_CMD = Path('C:/Windows/System32/cmd.exe')
CMD_SHA = '15cd209c995b7d3009c91ca40892d5b8f1fb162f3e5f10716642ea278e8e0d7b'

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def once(text, old, new):
    assert text.count(old) == 1, repr(old)
    return text.replace(old, new)

def write_new(name, text):
    with (HERE / name).open('x', encoding='utf-8', newline='\n') as stream:
        stream.write(text)

def main():
    folder = HERE / 'cook-v2'
    assert not folder.exists()
    folder.mkdir()
    # This single fixed Windows read is provenance only. No source mutation or
    # global no-alias relaxation; the newly created executable must have1link.
    assert sha(SYSTEM_CMD) == CMD_SHA and SYSTEM_CMD.stat().st_size < 1048576
    copied = folder / 'OwnedCmd.exe'
    with copied.open('xb') as stream:
        stream.write(SYSTEM_CMD.read_bytes())
    assert copied.stat().st_nlink == 1 and sha(copied) == sha(SYSTEM_CMD) == CMD_SHA
    launcher = HERE / 'ZoneFPVHeadlessCooker.exe'
    copied_launcher = folder / launcher.name
    assert sha(launcher) == 'ccd34a01fecc09e3c6834bedf2fc511b26593f7dfd8aaad314c4bb3c2ff29b5e'
    with copied_launcher.open('xb') as stream:
        stream.write(launcher.read_bytes())
    assert copied_launcher.stat().st_nlink == 1 and sha(copied_launcher) == sha(launcher)
    driver = (HERE / 'run_cook5_headless_once.py').read_text(encoding='utf-8')
    driver = once(driver, 'CMD = Path("C:/Windows/System32/cmd.exe")', 'CMD = HERE / "cook-v2/OwnedCmd.exe"')
    driver = once(driver, 'PLAN = HERE / "cook5-headless-plan.json"', 'PLAN = HERE / "cook5-headless-plan-v2.json"')
    driver = once(driver, 'ATTEMPT = HERE / "cook5-headless-attempt"', 'ATTEMPT = HERE / "cook-v2/cook5-headless-attempt"')
    driver = once(driver, 'LAUNCHER = HERE / "ZoneFPVHeadlessCooker.exe"', 'LAUNCHER = HERE / "cook-v2/ZoneFPVHeadlessCooker.exe"')
    write_new('run_cook5_headless_once_v2.py', driver)
    inspect = (HERE / 'inspect_cook5_headless.py').read_text(encoding='utf-8')
    inspect = once(inspect, 'path = HERE / "run_cook5_headless_once.py"', 'path = HERE / "run_cook5_headless_once_v2.py"')
    write_new('inspect_cook5_headless_v2.py', inspect)
    registry = (HERE / 'verify_cook5_headless_registry.py').read_text(encoding='utf-8')
    registry = registry.replace('cook5-headless-attempt', 'cook-v2/cook5-headless-attempt')
    registry = registry.replace('cook5-headless-plan.json', 'cook5-headless-plan-v2.json')
    registry = registry.replace('cook5-headless-registry-review.json', 'cook5-headless-registry-review-v2.json')
    write_new('verify_cook5_headless_registry_v2.py', registry)
    derive = (HERE / 'derive_cook5_headless_package.py').read_text(encoding='utf-8')
    derive = derive.replace('cook5-headless-attempt', 'cook-v2/cook5-headless-attempt')
    derive = derive.replace('cook5-headless-plan.json', 'cook5-headless-plan-v2.json')
    derive = derive.replace('cook5-headless-registry-review.json', 'cook5-headless-registry-review-v2.json')
    derive = derive.replace('run_cook5_headless_once.py', 'run_cook5_headless_once_v2.py')
    write_new('derive_cook5_headless_package_v2.py', derive)
    test = (HERE / 'test_visible_hair_cook_plan.py').read_text(encoding='utf-8')
    test = test.replace('import run_cook5_headless_once as cook', 'import run_cook5_headless_once_v2 as cook')
    test = test.replace("'run_cook5_headless_once.py'", "'run_cook5_headless_once_v2.py'")
    test = test.replace("'inspect_cook5_headless.py'", "'inspect_cook5_headless_v2.py'")
    test = test.replace("'verify_cook5_headless_registry.py'", "'verify_cook5_headless_registry_v2.py'")
    test = test.replace("'derive_cook5_headless_package.py'", "'derive_cook5_headless_package_v2.py'")
    write_new('test_visible_hair_cook_plan_v2.py', test)
    report = {'state': 'v2_owned_cmd_unique_copy_and_new_derivatives_prepared_not_launched',
              'system_source': str(SYSTEM_CMD), 'system_source_nlink': SYSTEM_CMD.stat().st_nlink,
              'read_only_source_sha256': CMD_SHA, 'copy': str(copied), 'copy_nlink': copied.stat().st_nlink,
              'copy_sha256': sha(copied), 'old_plan_preserved_sha256': sha(HERE / 'cook5-headless-plan.json'),
              'old_driver_preserved_sha256': sha(HERE / 'run_cook5_headless_once.py'),
              'launcher_sha256': sha(copied_launcher), 'SDK_launched': False, 'Windows_written': False}
    write_new('COOK_V2_DERIVATIVE.json', json.dumps(report, indent=2) + '\n')
    print('Prepared V2 unique cmd/new attempt; no SDK launch')

if __name__ == '__main__':
    main()
