> Historical RC3 review. [Current release](RELEASE_STATUS.md)

# ZoneFPV 0.3.0 RC3 — source review notes

RC3 is the current primary prerelease. Runtime Lua, native C/C++ source, tests and build/install scripts are published for review. Source includes required authored thermal support headers/C++ under tools/thermal-material/prototype/native; private audit captures, JSON evidence, logs and build outputs are excluded. Ready-to-install binaries/content are attached to the release separately.

See FEATURES_VERIFIED.md for implemented feature/source references and RELEASE_NOTES.md for the new features and remaining limits. Exact final package checks/hashes belong to the RC3 publication verification. Earlier RC2 test counts are historical and are not new tests of RC3. White distant areas and thermal after repeated flights are not established fixed; adaptive loading can lower applied distance under memory pressure.

The latest native release-only Deadline change returns false instead of JSON null to permit the existing bounded restoration retry. It retains identity/ownership proof and the same outstanding restoration ledger; unrelated failures do not acquire retry permission.

Compatible Win64 game and UE4SS EngineTick API/hook remain external requirements. The WinGDK layout is unsupported by this installer. Code is MIT; the separately licensed font and MinHook notices remain included.

---

## Archived RC2 review notes

# ZoneFPV 0.3.0 RC2 - review notes

The current native helper, native game bridge, runtime Lua and namespaced armament configs are included in this source tree. See RELEASE_NOTES.md for the RC1-to-RC2 changes, RELEASE_STATUS.md for validation limits and RC3-VERIFICATION.json for exact artifact hashes. All 74 Lua suites and syntax checks for 155 files passed again after the release-label change. The public source runner and isolated full-install/update/uninstall/rollback fixtures also passed.

RC2 reuses the locally tested helper, DLL and PAK unchanged. Its only runtime difference from that installed build is one FPV entry log label. Battery behavior is an approximate five-inch-quad model; no hardware-specific runtime or measured FPS improvement is claimed. Compatible game and UE4SS installations remain external dependencies.
