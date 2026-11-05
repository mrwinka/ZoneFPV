"""Unique read-only-provenance cmd+local MUI copies; no Windows/SDK writes."""
from pathlib import Path
import hashlib
import json

HERE = Path(__file__).resolve().parent

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def main():
    folder = HERE / 'cook-v2/command'
    folder.mkdir(exist_ok=False)
    rows = []
    for relative in ('cmd.exe', 'ru-RU/cmd.exe.mui', 'en-US/cmd.exe.mui'):
        source = Path('C:/Windows/System32') / relative
        target = folder / relative
        assert source.is_file() and source.stat().st_size < 1048576
        before = sha(source)
        target.parent.mkdir(parents=True, exist_ok=True)
        with target.open('xb') as stream:
            stream.write(source.read_bytes())
        assert sha(source) == sha(target) == before and target.stat().st_nlink == 1
        rows.append({'source_read_only': str(source), 'copy': str(target), 'bytes': target.stat().st_size,
                     'sha256': before, 'copy_nlink': target.stat().st_nlink})
    assert rows[0]['sha256'] == '15cd209c995b7d3009c91ca40892d5b8f1fb162f3e5f10716642ea278e8e0d7b'
    output = HERE / 'COPIED_CMD_RESOURCE_PROVENANCE.json'
    with output.open('x', encoding='utf-8') as stream:
        json.dump({'state': 'cmd_original_basename_and_two_MUI_companions_uniquely_copied_not_executed',
                   'files': rows, 'SDK_launched': False, 'Windows_written': False}, stream, indent=2); stream.write('\n')
    print(json.dumps({'report_sha256': sha(output)}))

if __name__ == '__main__':
    main()
