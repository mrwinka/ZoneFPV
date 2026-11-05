"""Two owned benign batches verify exact script quoting and exit propagation."""
from pathlib import Path
import hashlib
import json

import run_cook5_headless_once_v2 as cook
from owned_sdk_job import run_owned, safe

HERE = Path(__file__).resolve().parent

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def main():
    folder = HERE / 'cook-v2/pwsh-fixture'
    folder.mkdir(exist_ok=False)
    safe(cook.PWSH)
    batch = folder / 'batch with spaces.cmd'
    batch.write_bytes(b'@echo off\r\nif not "%~1"=="space value" exit /b 7\r\nif not "%~2"=="single\'quote" exit /b 8\r\necho EXACT_PWSH_BATCH_OK\r\nexit /b 0\r\n')
    cases = []
    for name, command, expected in [('success', {'program': str(batch), 'args': ['space value', "single'quote"]}, 0),
                                     ('failure', {'program': str(folder / 'exit13.cmd'), 'args': []}, 13)]:
        if name == 'failure':
            Path(command['program']).write_bytes(b'@echo off\r\nexit /b 13\r\n')
        script = folder / (name + '.ps1')
        script.write_text(cook.official_script(command), encoding='utf-8', newline='\n')
        arguments = [str(cook.PWSH), '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', str(script)]
        result = run_owned(arguments, folder, folder / (name + '.log'), folder / (name + '.json'), 5, sha(cook.PWSH))
        assert result['exit_code'] == expected and result['job_active_on_completion'] == 0
        assert result['state'] == ('owned_job_completed' if expected == 0 else 'owned_job_failed')
        if expected == 0:
            assert 'EXACT_PWSH_BATCH_OK' in (folder / (name + '.log')).read_text()
        cases.append({'name': name, 'exit_code': expected, 'script_sha256': sha(script),
                      'owned_job_sha256': sha(folder / (name + '.json')), 'stdout_sha256': sha(folder / (name + '.log'))})
    report = {'state': 'exact_PowerShell_batch_host_two_cases_passed_no_SDK',
              'root_executable': str(cook.PWSH), 'root_sha256': sha(cook.PWSH), 'root_nlink': cook.PWSH.stat().st_nlink,
              'read_only_System32_cmd_sha256': sha(cook.CMD), 'cases': cases, 'SDK_launched': False,
              'Windows_written': False, 'job_wrapper_sha256': sha(HERE / 'owned_sdk_job.py')}
    output = HERE / 'POWERSHELL_COOK_HOST_COMPATIBILITY.json'
    with output.open('x', encoding='utf-8') as stream:
        json.dump(report, stream, indent=2); stream.write('\n')
    print(json.dumps({'state': report['state'], 'report_sha256': sha(output)}))

if __name__ == '__main__':
    main()
