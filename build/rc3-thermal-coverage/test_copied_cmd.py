"""One owned benign batch through the byte-identical unique cmd copy; no SDK."""
from pathlib import Path
import hashlib
import json
import subprocess

from owned_sdk_job import run_owned, safe

HERE = Path(__file__).resolve().parent

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def main():
    folder = HERE / 'cook-v2/cmd-fixture'
    folder.mkdir(exist_ok=False)
    batch = folder / 'probe.cmd'
    batch.write_bytes(b'@echo off\r\nif not "%~1"=="space value" exit /b 7\r\nif not "%~2"=="tail-value" exit /b 8\r\necho OWNED_CMD_COMPAT_OK\r\nexit /b 0\r\n')
    program = safe(HERE / 'cook-v2/OwnedCmd.exe')
    assert sha(program) == '15cd209c995b7d3009c91ca40892d5b8f1fb162f3e5f10716642ea278e8e0d7b'
    arguments = [str(program), '/d', '/s', '/c', subprocess.list2cmdline([str(batch), 'space value', 'tail-value'])]
    result = run_owned(arguments, folder, folder / 'stdout.log', folder / 'owned-job.json', 5, sha(program))
    assert result['state'] == 'owned_job_completed' and result['exit_code'] == 0
    assert result['job_active_on_completion'] == 0 and result['assigned_before_resume'] is True
    assert 'OWNED_CMD_COMPAT_OK' in (folder / 'stdout.log').read_text()
    report = {'state': 'unique_copied_cmd_benign_batch_compatibility_passed', 'system_cmd_read_only_sha256': sha(Path('C:/Windows/System32/cmd.exe')),
              'copy_sha256': sha(program), 'copy_nlink': program.stat().st_nlink,
              'arguments': arguments, 'owned_job_sha256': sha(folder / 'owned-job.json'),
              'stdout_sha256': sha(folder / 'stdout.log'), 'SDK_launched': False, 'Windows_written': False}
    output = HERE / 'COPIED_CMD_COMPATIBILITY.json'
    with output.open('x', encoding='utf-8') as stream:
        json.dump(report, stream, indent=2); stream.write('\n')
    print(json.dumps({'state': report['state'], 'report_sha256': sha(output)}))

if __name__ == '__main__':
    main()
