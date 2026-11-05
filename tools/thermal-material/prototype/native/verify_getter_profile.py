"""Verify source getter profiles against hash-pinned PE files; never load them."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import audit_camera_native as native


def verify(game_path, dll_path, output):
    assert native.sha(game_path) == native.GAME_SHA, 'Unprofiled game file'
    assert native.sha(dll_path) == native.DLL_SHA, 'Unprofiled runtime file'
    game = native.pefile.PE(str(game_path), fast_load=True)
    dll = native.pefile.PE(str(dll_path), fast_load=True)
    dll.parse_data_directories(directories=[0])
    exports = {s.name.decode(): s for s in dll.DIRECTORY_ENTRY_EXPORT.symbols if s.name}
    profile_path = HERE / 'getter-export-profile.json'
    profile = json.loads(profile_path.read_text())
    header_path = HERE / 'ue4ss_camera_getter_profile.h'
    header = header_path.read_text()
    assert profile['dll_sha256'] == native.DLL_SHA and profile['game_sha256'] == native.GAME_SHA
    assert len(profile['entries']) == 30
    assert len({p['role'] for p in profile['entries']}) == 30
    lookup = profile['entries'][0]
    assert lookup['role'] == 'FindObject' and lookup['abi'] == 'FindObject5'
    assert lookup['rva'] == '0x374d90' and lookup['export'] == '?FindObject@UObjectGlobals@Unreal@RC@@YAPEAVUObject@23@PEAVUClass@23@PEAV423@PEB_W_NPEAUObjectSearcher@23@@Z'
    # A real pinned caller passes null fifth stack argument and zeroes the
    # class/outer/exact registers. The CALL itself is at 0x377972.
    assert dll.get_data(0x377962, 21).hex() == '48c7442420000000004533c933d233c9e819d4ffff'
    for p in profile['entries']:
        export = exports[p['export']]
        assert not export.forwarder and export.address == int(p['rva'], 16)
        code = dll.get_data(export.address, 32)
        assert code.hex() == p['bytes32'] and hashlib.sha256(code).hexdigest() == p['sha256']
        source = re.search(r'\{Role::' + p['role'] + r', Abi::' + p['abi'] + r', "([^"]+)", (0x[0-9a-f]+), \{([^}]+)\}\}', header)
        assert source and source[1] == p['export'] and int(source[2], 16) == export.address
        assert bytes(int(b, 16) for b in source[3].split(',')) == code
    camera = json.loads((HERE.parent / 'camera-native-entry-audit.json').read_text())
    assert native.sha(HERE.parent / 'camera-native-entry-audit.json') == 'a33f497824101ea2b9a874f4090bc1ba09fe71078f8618d65c170f6c60c6fb43'
    game_windows = re.findall(r'\{ (0x[0-9a-f]+), \{([^}]+)\} \}', header)
    assert len(game_windows) == 2
    for (rva_text, source_bytes), name in zip(game_windows, ['AddOrUpdateBlendable', 'RemoveBlendable']):
        audited = camera['camera_exec_thunks'][name]
        assert rva_text == audited['rva']
        code = bytes(int(b, 16) for b in source_bytes.split(','))
        assert code == bytes.fromhex(audited['bytes'])[:32] == game.get_data(int(rva_text, 16), 32)
    for rva, storage in [(0x366950, 0xf69e40), (0x366900, 0xf67de8)]:
        code = dll.get_data(rva, 8)
        assert code[:3] == bytes.fromhex('488d05') and code[7] == 0xc3
        assert rva + 7 + int.from_bytes(code[3:7], 'little', signed=True) == storage
    assert dll.get_data(0x1d8730, 4).hex() == '488b01c3'  # scalar NameWord; not sret
    assert dll.get_data(0x1d7be0, 8).hex() == '8b018902488bc2c3'  # excluded sret getter
    result = {
        'schema': 1, 'state': 'offline_pe_profiles_match_source',
        'verification_script_sha256': native.sha(Path(__file__)),
        'game_sha256': native.GAME_SHA, 'runtime_sha256': native.DLL_SHA,
        'source_profile_sha256': native.sha(header_path),
        'json_profile_sha256': native.sha(profile_path),
        'export_profiles_verified': 30, 'game_camera_windows_verified': 2,
        'static_type_storage_lea_targets_verified': 2,
        'qualified_class_lookup': {'export_rva': '0x374d90', 'abi': 'pointer(class, outer, wchar_t const*, bool, searcher)',
            'explicit_fifth_argument': 'null ObjectSearcher*', 'actual_fifth_slot_setup_rva': '0x377962',
            'actual_call_instruction_rva': '0x377972', 'cold_native_metadata_interning_or_cache_updates_possible': True},
        'scalar_vs_aggregate_fname_return_checked': True,
        'binaries_loaded_or_executed': False, 'live_memory_read': False,
        'runtime_or_installed_files_modified': False,
        'limit': 'Offline whole-file hashes checked. Future bindModules verifies mapped PE headers/RVAs/32-byte windows, not a full mapped-image hash or initialized live offset maps.'
    }
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(result, indent=2) + '\n', encoding='utf-8')
    print(json.dumps({'state': result['state'], 'exports': 30, 'game_windows': 2, 'report': str(output)}))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--game-exe', type=Path, required=True)
    parser.add_argument('--ue4ss-dll', type=Path, required=True)
    parser.add_argument('--output', type=Path, default=HERE / 'build-reflection' / 'getter-profile-verification.json')
    args = parser.parse_args()
    verify(args.game_exe, args.ue4ss_dll, args.output)
