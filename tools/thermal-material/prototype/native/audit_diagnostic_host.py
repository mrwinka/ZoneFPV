"""Source/build evidence only. Reads our standalone PE; never loads target code."""
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
BUILD = HERE / 'build-diagnostic'


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def record(path):
    return {'path': path.relative_to(ROOT).as_posix(), 'bytes': path.stat().st_size, 'sha256': sha(path)}


def main():
    frozen = {
        HERE / 'native_camera_descriptor.h': '1a0767623bc46e0b0eca3beaa6d8cd47219dc07c52bc11a2287f0cd8015a2622',
        HERE / 'native_camera_reflection_provider.h': '2f795a3df2033b86a4d8666fb7e9a6486eceb915c58039086f6022903723ccdc',
        HERE / 'ue4ss_camera_getter_profile.h': 'b72bb47692657cbf1872ea205439277ed3a5068ed853958fe83e22e4c1dc814d',
        HERE / 'native_camera_reflection_test.cpp': '3cd7374ed4a62f87f693250e72ddd2f27077c1b61b2cb2f3ae29bbbcf1cd9439',
        HERE / 'reflection-provider-audit.json': '2415d882f2bd3c473b2d3dc6e5d1a88b028f8b373847e757b0294cb7af0bb3c5',
        HERE / 'native-camera-kernel-audit.json': '9009f4e8f3071f8e4d3c6c78a382ccc1ef3688292d6b05eef9b2f08c738556a4',
        HERE.parent / 'camera-native-entry-audit.json': 'a33f497824101ea2b9a874f4090bc1ba09fe71078f8618d65c170f6c60c6fb43',
        HERE.parent / 'interface-provider-audit.json': '4ecd1a34077c69a5c664de8f08266729e3eaaa771cf77936ea0be0af18c3c429',
        HERE.parent / 'native-camera-implementation-plan.json': '0d3f9a207b995386de13751318c14c82225bc27c945bda18106a596b5d2f08f3',
    }
    for path, expected in frozen.items():
        if sha(path) != expected:
            raise RuntimeError(f'Frozen prerequisite changed: {path}')
    reviewed_host_hash = '44f82f280dc3928b6eda1f8fecf476270864a368a6502b4b6476e20aae3a70be'
    if sha(HERE / 'native_camera_diagnostic_host.h') != reviewed_host_hash:
        raise RuntimeError('Diagnostic host changed after independent final review')
    log_bytes = (BUILD / 'test.log').read_bytes()
    log = log_bytes.decode('utf-16' if log_bytes[:2] in (b'\xff\xfe', b'\xfe\xff') else 'utf-8-sig')
    final_marker = 'PASS 17 read-only native diagnostic host contracts using frozen Provider and injected memory/getters; Windows target factory compile-only, no target DLL/game/editor execution, no runtime integration.'
    if final_marker not in log or sum(line.startswith('PASS ') for line in log.splitlines()) != 18:
        raise RuntimeError('Expected complete fresh 17-contract MSVC test log')
    sample = json.loads((BUILD / 'injected-candidate-report.json').read_text())
    locale_sample = json.loads((BUILD / 'injected-locale-report.json').read_text())
    if not (sample['metadata_complete'] and sample['mutation_allowed'] is False and
            sample['current_camera_authority'] == 'unavailable' and
            sample['query_epoch_is_world_epoch'] is False and
            locale_sample['sequence'] == 4096 and locale_sample['memory_reads'] == 123456):
        raise RuntimeError('Injected serialized-report contract changed')
    # Existing local offline PE parser; no package install and no target PE load.
    sys.path.insert(0, str(ROOT.parent / 'research' / 'pe-analysis'))
    import pefile
    pe = pefile.PE(str(BUILD / 'NativeCameraDiagnosticTest.exe'), fast_load=True)
    pe.parse_data_directories(directories=[1])
    imports = sorted(entry.dll.decode('ascii') for entry in pe.DIRECTORY_ENTRY_IMPORT)
    if imports != ['KERNEL32.dll']:
        raise RuntimeError(f'Unexpected standalone dependencies: {imports}')
    sources = [HERE / name for name in (
        'native_camera_diagnostic_host.h', 'native_camera_diagnostic_windows.h',
        'native_camera_diagnostic_windows.cpp', 'native_camera_diagnostic_test.cpp',
        'Test-DiagnosticHost.ps1', 'audit_diagnostic_host.py')]
    outputs = [BUILD / name for name in ('test.log', 'injected-candidate-report.json',
               'injected-locale-report.json', 'NativeCameraDiagnosticTest.exe', 'NativeCameraDiagnosticWindows.obj')]
    source_evidence = [ROOT / name for name in ('src/native_game_bridge.cpp', 'src/native_pda_geometry.h',
                       'mod/Scripts/native_bridge.lua', 'mod/Scripts/main.lua', 'mod/Scripts/owner_context.lua',
                       'mod/Scripts/local_controller.lua', 'mod/Scripts/pda_geometry.lua', 'mod/Scripts/scheduler.lua')]
    report = {
        'schema': 1,
        'state': 'source_only_readonly_candidate_host_frozen_no_live_validation',
        'created_utc': datetime.now(timezone.utc).isoformat(),
        'scope': {
            'all_new_source_under': 'tools/thermal-material/prototype/native/',
            'runtime_src_mod_sdk_installed_files_changed': False,
            'frozen_prerequisites_unchanged': True,
            'target_modules_loaded_or_executed': False,
            'game_editor_or_live_process_memory_used': False,
            'windows_production_factory_compiled_only': True,
            'runtime_export_or_file_protocol_integrated': False,
        },
        'source_and_output_hashes': [record(path) for path in sources + outputs],
        'frozen_prerequisites': [record(path) for path in frozen],
        'runtime_source_evidence_readonly': [record(path) for path in source_evidence],
        'grounded_entry_map': [
            {'source': 'mod/Scripts/scheduler.lua:3-18,25-41; main.lua:1394-1420,1484',
             'fact': 'Established Lua ExecuteInGameThread EngineTick route renews one synchronous pump. No ProcessEvent worker fallback. A future diagnostic must be called synchronously INSIDE this route, never DllMain or a worker.'},
            {'source': 'mod/Scripts/main.lua:868-880,1075-1083; local_controller.lua:29-39; owner_context.lua:38-46',
             'fact': 'CURRENT local-player PlayerController backlink feeds Lua ownerEpoch. This native bridge has no independently discovered current-player/session epoch provider.'},
            {'source': 'mod/Scripts/main.lua:948-975,1018,1342-1343',
             'fact': 's.camera is newly spawned CameraActor. Candidate Context.camera is s.camera.CameraComponent; cameraActor is s.camera, NOT s.pawn; world is s.world. Current view-target and owner checks are Lua session logic.'},
            {'source': 'src/native_game_bridge.cpp:34-45,279-295,418-433,448-450,565-566',
             'fact': 'Bridge holds pawn/core/guid and caller token, not FPV camera or world epoch. Root derives from actual bridgeModule filename; detours permanently pin self. Caller tokens do not form a replay watermark.'},
            {'source': 'src/native_pda_geometry.h:63-72,164-167,194-235; mod/Scripts/pda_geometry.lua:41-53',
             'fact': 'Existing synchronous zero-Lua-ABI geometry export is a grounded integration pattern. First native calling-thread binding alone is NOT EngineTick attestation. Lua counter reset/status clearing and native request deletion are correlation, not native session authority.'},
        ],
        'implemented_host': {
            'actual_factory': 'LoadedDiagnostic::openForCallingThread in native_camera_diagnostic_windows.cpp',
            'loaded_module_retention': 'GetModuleHandleExW flags0 retains already-loaded game and UE4SS. Retained named game must equal current process main module. Frozen bindAlreadyLoaded checks PE identities, export RVAs and byte windows. Provider/CandidateHost destruction precedes FreeLibrary release of runtime then game.',
            'session': '16-byte BCryptGenRandom system-preferred nonce generated natively; both nonzero words required. Nonce supplies report/session correlation and stale replay rejection, NOT security authorization or world identity.',
            'query_epoch': 'Host-owned atomic cancelled by close/terminal clock failure and advanced per accepted attempt. Never set from file data. Explicitly NOT Lua/world/session authority.',
            'candidate_capture': 'Protected reads of existing profiled UObject/GUObject layout. All3 identities captured twice before getters and once after both acquisitions. Dynamic object/template and slot flags checked. Positive serial required before Provider; serial0 returned as observed-unavailable without allocation or getter.',
            'reflection': 'Frozen Provider acquires Add+Remove independently with DEFAULT ABSENT SignaturePolicy. Raw descriptors only. Failed/incomplete pair publishes no Add/Remove metadata. Raw candidate observations may already be stale and are never a lease.',
            'report': 'Typed Report has no ValidatedFunction, Contract, ScopeSnapshot, Lease, Parameters or InterfaceValue. JSON always reports current_camera_authority=unavailable, EngineTick attestation unavailable, mutation_allowed=false. Classic numeric locale protects the protocol.',
            'request_format': 'ZFPVCD1 <native nonce high hex> <native nonce low hex> <decimal sequence> <camera component hex> <camera actor hex> <world hex> newline',
            'no_mutation_surface': 'No ProcessEvent, material factory, scalar setter, camera array accessor, GC/weak serial allocator, UObject root setter, detour, Lua export or file I/O adapter.',
        },
        'bounds': {
            'host_lifetime_ms': 60000, 'maximum_accepted_attempts': 8,
            'request_max_bytes': 256, 'max_memory_reads_per_pair': 140000,
            'max_getters_per_pair': 320, 'max_native_camera_classes': 16,
            'accepted_attempt_consumed_before_capture_or_getters': True,
            'automatic_retry': False,
            'expiry_clock_rollback_or_clock_exception_terminal': True,
            'fixture_pair_getter_calls': sample['getter_calls'],
            'fixture_pair_memory_reads': sample['memory_reads'],
            'not_native_timings_or_per_frame_budget': True,
        },
        'validation': {
            'command': 'powershell -NoProfile -ExecutionPolicy Bypass -File tools/thermal-material/prototype/native/Test-DiagnosticHost.ps1',
            'source_evidence_command': 'python -B tools/thermal-material/prototype/native/audit_diagnostic_host.py',
            'compiler': 'Installed MSVC x64 via vswhere/vcvars64',
            'flags': ['/W4', '/WX', '/EHsc', '/std:c++17', '/O2', '/MT'],
            'contracts_passed': 17, 'test_executable_imports': imports,
            'windows_production_object_compiled_not_executed': True,
            'fixture_source': 'Unchanged frozen native_camera_reflection_test.cpp included with its main renamed. Existing provider suite is NOT implicitly rerun.',
            'strict_json_parse_of_candidate_and_hostile_global_locale_outputs': True,
            'broad_native_runtime_or_numeric_suite_rerun': False,
        },
        'independent_review': {
            'reviewer': 'native_camera_slice_review',
            'fixed': ['Terminal expiry/clock fault cannot resurrect after rollback', 'Classic locale for JSON independent of embedded host global grouping', 'Retained game must equal main executable'],
            'assessment': 'No further material finding within candidate-only source scope; Provider destruction ordering and no-partial-descriptor publication checked.',
            'reviewed_host_sha256': reviewed_host_hash,
        },
        'official_api_sources': [
            {'url': 'https://learn.microsoft.com/en-us/windows/win32/api/libloaderapi/nf-libloaderapi-getmodulehandleexw',
             'supports': 'Already-loaded EXE/DLL handle acquisition and reference increment with flags0; caller decrements with FreeLibrary. Basename lookup may be ambiguous when duplicate modules exist.'},
            {'url': 'https://learn.microsoft.com/en-us/windows/win32/api/bcrypt/nf-bcrypt-bcryptgenrandom',
             'supports': 'System-preferred RNG accepts NULL algorithm handle with BCRYPT_USE_SYSTEM_PREFERRED_RNG and returns NTSTATUS.'},
        ],
        'future_authorized_diagnostic_handoff': [
            'Separately review and integrate a SMALL zero-Lua-ABI diagnostic export into the existing bridge; it is NOT implemented or installed here. Run open/inspect only from established EngineTick, outside DllMain. Retain LoadedDiagnostic and owner DLL code until synchronous acquisition has returned; close before owner unload. No periodic default calls.',
            'Use native bridgeModule-derived owned directory. No caller path parameter. Canonical-path/receipt provenance and bounded atomic report/control I/O still need explicit implementation/review; existing Lua root is not natively cross-checked. Do not copy request deletion as replay authority.',
            'Export native session nonce as HEX STRINGS. Lua must preserve strings without tonumber conversion (uint64 nonce exceeds Lua precise integer range). Require exact native session and monotonically next sequence; match both in response and clear stale status before publication.',
            'Inside CURRENT contextBarrier/EngineTick session, capture s.camera.CameraComponent, s.camera and s.world addresses only after current Lua local-player/session identity/backlink checks. These remain CANDIDATES. Native Outer/GetWorld and serial checks independently qualify descriptor reads, not current-camera ownership.',
            'Explicitly request one cold read-only sample. Record complete raw FName words/flags/property type/regions/thunks, serial readiness, class chain and missing-offset-map exceptions. A failed accepted attempt requires a new explicit next sequence, never automatic retry.',
            'Record actual target module full paths/source-file hashes against installed receipt and original offline audit, and report any duplicate same-basename runtime ambiguity. Factory profiles mapped header/RVA/prefix bytes only; full mapped-image integrity is not established.',
            'Only after actual live diagnostic and separate authority/GC/interface/provider review may any production dispatch path be considered. Current source exposes no mutation-ready policy or capability.',
        ],
        'still_unavailable': [
            'No native independent CURRENT local-player/FPV session/camera provider, native EngineTick attestation or world tear-state source. A query epoch cannot substitute for them.',
            'No UObject GC retention. Serial checks observe identity but do not hold a strong reference or stop an uncoordinated collector between reads/getters. EngineTick/collector behavior remains target-unverified.',
            'Positive dynamic serial remains mandatory. Parent offline follow-up found AllocateSerialNumber static int(int) RVA0x3afdc0 and FWeakObjectPtr ctor0x34fe20->assignment0x3e1340; allocator serial0 branch calls Conv_ObjectToSoftObjectReference0x427eb0/Kismet. These exports are NOT a reviewed read-only allocator and are not invoked here.',
            'No FName string/allowed flag policy promoted from fixture values. Raw output supplies evidence for future review, not a valid call contract. Non-native BlueprintGeneratedClass chains remain unsupported.',
            'Two repeated function snapshots and an Add/Remove pair are not an all-writer atomic revision. No immutable metadata cache or low-cost per-frame proof implemented; fixture counts are not native timing evidence.',
            'The60-second lifetime and read/getter limits are boundary admission/cancellation checks. A synchronous target getter cannot be preempted by this host and may block beyond that interval; no native elapsed-time guarantee is claimed.',
            'Production factory and all target UE4SS getters remain unexecuted. Module lifetime refs and Windows system RNG are implemented source, not observed target behavior. Actual UE4SS private offset map readiness may fail.',
            'No interface pointer, operation-specific ObjectPointer-only dispatch, borrowed-original GC collector/pool, compositor application, shader/render/cook/pixel validation or runtime installation performed.',
        ],
        'ready_for_runtime_dispatch': False,
        'live_validation_claimed': False,
    }
    output = HERE / 'diagnostic-host-audit.json'
    output.write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    print(json.dumps({'state': report['state'], 'contracts': 17, 'audit': str(output), 'sha256': sha(output)}))


if __name__ == '__main__':
    main()
