"""Rebase reviewed official cook driver in new folder; never launches it."""
from pathlib import Path
import hashlib
import json
import shutil
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OLD = ROOT / 'build/rc3-signed-depth-diagnostic'

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def once(text, old, new):
    assert text.count(old) == 1, repr(old)
    return text.replace(old, new)

def write_new(name, text):
    with (HERE / name).open('x', encoding='utf-8', newline='\n') as stream:
        stream.write(text)

def main(baseline_path, baseline_sha, baseline_state):
    path = Path(baseline_path).resolve(strict=True)
    assert path.is_relative_to(ROOT) and sha(path) == baseline_sha
    baseline = json.loads(path.read_text(encoding='utf-8-sig'))
    assert baseline['state'] == baseline_state and baseline['verified_runtime_files'] == len(baseline['runtime_hashes']) == 134
    assert baseline['asset_owner_receipt_sha256'] == '409ad105da2a7d75aa82ac89adebcea79c2a2e404231c46ce7b38bebec3138a5'
    relative = path.relative_to(ROOT).as_posix()
    driver = (OLD / 'run_cook5_headless_once.py').read_text(encoding='utf-8')
    driver = driver.replace('build/rc3-coverage-diagnostic/cook5-headless-plan.json', 'build/rc3-signed-depth-diagnostic/cook5-headless-plan.json')
    driver = driver.replace('aa0247da1068aa01a09032ec1892bd0d34a1fba743c7b9a33130b47bdc718b99', '7b0bde7c7add681e8adfb0a43737437db0b295e141e19bb5642899d4075c0e66')
    driver = driver.replace('build/rc3-coverage-diagnostic/cook5-headless-attempt/COOK_RUN.json', 'build/rc3-signed-depth-diagnostic/cook5-headless-attempt/COOK_RUN.json')
    driver = driver.replace('247154cfa2260d49f1ed38426b2a0ef8c3ac501dd2244757496bcdcf64791bcf', '2d316b53549ebf850cbdf02cb9919fd88bfbfe8f7dec5a4a0b9d5b41691d9a04')
    driver = driver.replace('build/rc3-modular-coverage-retry/LOCAL_INSTALL.json', relative)
    driver = driver.replace('7aabe84d96e8c73d235c93c424d98a39bbab7c8b65816132134d83b590c9840a', baseline_sha)
    driver = driver.replace('modular_coverage_runtime_installed_unverified_in_game', baseline_state)
    driver = driver.replace('build/rc3-coverage-diagnostic/LOCAL_INSTALL.json', 'build/rc3-signed-depth-diagnostic/ASSET_OWNER_INSTALL.json')
    driver = driver.replace('f17e2e8dd69e05cbff4f30827573a4afaeb093315f077bbb3c043d62e7036e0e', '409ad105da2a7d75aa82ac89adebcea79c2a2e404231c46ce7b38bebec3138a5')
    driver = driver.replace('verified_five_source_backup_before_whitehot_author', 'verified_five_source_backup_before_visible_hair_author')
    driver = once(driver, 'before["baseline_sha256"] != "' + baseline_sha + '"',
                  'before["baseline_sha256"] != "7b48a5e6222e0c2e51f6febeb334642f9c08afaa195fa430738af3a43111d884"')
    driver = once(driver, 'script = ROOT / "tools/thermal-material/author_material.py"', 'script = HERE / "author_material_visible_hair.py"')
    driver = once(driver, 'build_script = ROOT / "tools/thermal-material/build_material.ps1"', 'build_script = HERE / "build_visible_hair.ps1"')
    driver = once(driver, '    ledger = Path(author["asset_ownership_ledger"])\n', '''    actual = author.get("visible_hair_graph_readback", {})
    authored_run = json.loads((HERE / "author-attempt/AUTHOR_RUN.json").read_text(encoding="utf-8-sig"))
    if (author["hlsl_sha256"] != "df494ab94a940fda2319803b763899d7339a7f4f6c6352c3898b30eff7bfe279"
            or actual.get("code_normalized_utf8_sha256") != "26fc44b80d2a43163b9c2f1fe104394365e8ba850e509bf5417ca28fd899c1a4"
            or actual.get("scene_textures_actual") != author.get("scene_textures")
            or actual.get("all_scene_textures_unfiltered") is not True
            or authored_run.get("state") != "visible_hair_source_authored_not_cooked"
            or authored_run.get("build_token") != token or authored_run.get("native_expression_readback") != actual
            or authored_run.get("source_material_sha256") != driver.sha(pp)):
        raise RuntimeError("Fresh bounded visible-hair author/readback closure required")
    ledger = Path(author["asset_ownership_ledger"])
''')
    driver = once(driver, 'ROOT = HERE.parents[1]\n', '''ROOT = HERE.parents[1]
CMD = Path("C:/Windows/System32/cmd.exe")
DEADLINE_SECONDS = 1800

def owned_job():
    spec = importlib.util.spec_from_file_location("visible_hair_cook_owned_job", HERE / "owned_sdk_job.py")
    module = importlib.util.module_from_spec(spec); spec.loader.exec_module(module)
    return module
''')
    driver = once(driver, '    old = prior_plan(driver, mod)\n    if (plan["driver_sha256"]',
                  '    old = prior_plan(driver, mod)\n    if plan.get("deadline_seconds") != DEADLINE_SECONDS or plan.get("job_wrapper_sha256") != driver.sha(HERE / "owned_sdk_job.py") or plan.get("cmd_sha256") != driver.sha(CMD):\n        raise RuntimeError("Frozen owned-job/deadline/command host changed")\n    if (plan["driver_sha256"]')
    driver = once(driver, 'HERE / "headless_cooker_launcher.cpp", HERE / "Build-HeadlessLauncher.ps1"]',
                  'HERE / "headless_cooker_launcher.cpp", HERE / "Build-HeadlessLauncher.ps1",\n              HERE / "owned_sdk_job.py", CMD, HERE / "author-attempt/AUTHOR_RUN.json", HERE / "SDK_JOB_REVIEW.json"]')
    driver = once(driver, '"author_token": token,\n            "source_package_names"',
                  '"author_token": token, "deadline_seconds": DEADLINE_SECONDS,\n            "job_wrapper_sha256": driver.sha(HERE / "owned_sdk_job.py"), "cmd_sha256": driver.sha(CMD),\n            "source_package_names"')
    launch_old = '''    with (ATTEMPT / "stdout.log").open("xb") as stream:
        process = subprocess.Popen(["cmd.exe", "/d", "/s", "/c", subprocess.list2cmdline([command["program"], *command["args"]])],
                  cwd=command["cwd"], stdin=subprocess.DEVNULL, stdout=stream, stderr=subprocess.STDOUT, creationflags=subprocess.CREATE_NO_WINDOW)
        code = process.wait()
'''
    launch_new = '''    job_result = owned_job().run_owned([str(CMD), "/d", "/s", "/c", subprocess.list2cmdline([command["program"], *command["args"]])],
                  Path(command["cwd"]), ATTEMPT / "stdout.log", ATTEMPT / "owned-job.json", DEADLINE_SECONDS, plan["cmd_sha256"])
    code = job_result["exit_code"] if job_result["state"] == "owned_job_completed" else 1460
'''
    driver = once(driver, launch_old, launch_new)
    driver = once(driver, '"exit_code": code, "pid": process.pid,',
                  '"exit_code": code, "pid": job_result["root_pid"], "owned_job_sha256": driver.sha(ATTEMPT / "owned-job.json"),')
    driver = driver.replace('WhiteHot', 'visible-hair').replace('whitehot', 'visible_hair')
    write_new('run_cook5_headless_once.py', driver)
    for name in ('inspect_cook5_headless.py', 'verify_cook5_headless_registry.py'):
        write_new(name, (OLD / name).read_text(encoding='utf-8'))
    derive = (OLD / 'derive_cook5_headless_package.py').read_text(encoding='utf-8')
    derive = derive.replace('build/rc3-modular-coverage-retry/LOCAL_INSTALL.json', relative)
    derive = derive.replace('7aabe84d96e8c73d235c93c424d98a39bbab7c8b65816132134d83b590c9840a', baseline_sha)
    derive = derive.replace('modular_coverage_runtime_installed_unverified_in_game', baseline_state)
    derive = derive.replace('build/rc3-coverage-diagnostic/LOCAL_INSTALL.json', 'build/rc3-signed-depth-diagnostic/ASSET_OWNER_INSTALL.json')
    derive = derive.replace('f17e2e8dd69e05cbff4f30827573a4afaeb093315f077bbb3c043d62e7036e0e', '409ad105da2a7d75aa82ac89adebcea79c2a2e404231c46ce7b38bebec3138a5')
    derive = derive.replace('coverage_diagnostic_bundle_installed_unverified_in_game', 'signed_depth_diagnostic_assets_installed_unverified_in_game')
    derive = once(derive, '    mod.HERE = OUTPUT\n', '''    owned_job_path = COOK / "owned-job.json"
    mod.no_alias(owned_job_path)
    owned_job = read(owned_job_path)
    assert sha(owned_job_path) == run["owned_job_sha256"]
    assert owned_job["state"] == "owned_job_completed" and owned_job["exit_code"] == 0
    assert owned_job["job_active_on_completion"] == 0 and owned_job["timed_out"] is False
    assert owned_job["deadline_seconds"] == 1800 and owned_job["assigned_before_resume"] is True
    mod.HERE = OUTPUT
''')
    derive = once(derive, 'stdout: run["stdout_sha256"], REGISTRY_REVIEW:',
                  'stdout: run["stdout_sha256"], owned_job_path: sha(owned_job_path), REGISTRY_REVIEW:')
    write_new('derive_cook5_headless_package.py', derive)
    for name in ('ZoneFPVHeadlessCooker.exe', 'headless_cooker_launcher.cpp', 'Build-HeadlessLauncher.ps1'):
        target = HERE / name
        assert not target.exists()
        shutil.copy2(OLD / name, target)
        assert sha(target) == sha(OLD / name)
    source_paths = [OLD / name for name in ('run_cook5_headless_once.py', 'inspect_cook5_headless.py', 'verify_cook5_headless_registry.py', 'derive_cook5_headless_package.py',
                    'ZoneFPVHeadlessCooker.exe', 'headless_cooker_launcher.cpp', 'Build-HeadlessLauncher.ps1')]
    current_paths = [HERE / name for name in ('run_cook5_headless_once.py', 'inspect_cook5_headless.py', 'verify_cook5_headless_registry.py', 'derive_cook5_headless_package.py',
                    'ZoneFPVHeadlessCooker.exe', 'headless_cooker_launcher.cpp', 'Build-HeadlessLauncher.ps1')]
    report = {'state': 'official_cook_derivatives_prepared_not_launched',
              'current_runtime_receipt': relative, 'current_runtime_receipt_sha256': baseline_sha,
              'current_runtime_state': baseline_state, 'source_backup_original_runtime_sha256': '7b48a5e6222e0c2e51f6febeb334642f9c08afaa195fa430738af3a43111d884',
              'source_sha256': {p.relative_to(ROOT).as_posix(): sha(p) for p in source_paths + current_paths + [Path(__file__)]},
              'bounded_owned_job_seconds': 1800, 'SDK_executed': False, 'target_writes': 0}
    write_new('COOK_DERIVATIVE_PINS.json', json.dumps(report, indent=2) + '\n')
    print('Prepared official cook+inventory+registry derivatives; no launch')

if __name__ == '__main__':
    if len(sys.argv) != 4:
        raise RuntimeError('Explicit current runtime receipt path, SHA, state required')
    main(*sys.argv[1:])
