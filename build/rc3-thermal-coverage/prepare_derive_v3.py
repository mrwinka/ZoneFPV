"""Preserve V2 source, repair actual assets-only schema; no derivation run."""
from pathlib import Path
import hashlib

HERE = Path(__file__).resolve().parent

def main():
    freezer = HERE / 'freeze_hair_assets.py'
    old = freezer.read_bytes()
    assert hashlib.sha256(old).hexdigest() == '7364ca57f55ed50ab990d828dc140ab798b860ccf6ed0d7adbf406da563d6e36'
    with (HERE / 'freeze_hair_assets.before-bound.py').open('xb') as stream:
        stream.write(old)
    source = (HERE / 'derive_cook5_headless_package_v2.py').read_text(encoding='utf-8')
    old = '    assert Path(runtime["target"]) == Path(owner["target"])'
    replacement = '''    assert Path(runtime["paks_root"]).resolve() == Path(owner["paks_root"]).resolve()
    assert Path(runtime["target"]).resolve().parents[4] / "Content/Paks/~mods" == Path(owner["paks_root"]).resolve()
    assert owner["mount_binding"]["root_mount_receipt_sha256"] == "98d428add05925b23aa8f15a5f5339584b9230f0156030cd58d04d14ee00027e"
    assert owner["parent_asset_owner_receipt_sha256"] == "f17e2e8dd69e05cbff4f30827573a4afaeb093315f077bbb3c043d62e7036e0e"'''
    assert source.count(old) == 1
    with (HERE / 'derive_cook5_headless_package_v3.py').open('x', encoding='utf-8', newline='\n') as stream:
        stream.write(source.replace(old, replacement))
    print('V3source/schema prepared; freezer before-copy preserved; no derivation run')

if __name__ == '__main__':
    main()
