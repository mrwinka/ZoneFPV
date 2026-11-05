# RC3 validation status — 2026-11-05

This is a prerelease. Package coherence and offline tests do not prove game-version compatibility, sustained performance or repeated-flight thermal correctness.

## Checks completed for this package

- All 149 release-manifest entries verified: 145 runtime files and all four armament/thermal containers.
- All 98 Lua modules compiled without execution; all 96 statically identified local Lua import targets are present. `aircraft_profile_fields.inc` is included. `UEHelpers` must come from a compatible UE4SS runtime.
- All seven PowerShell scripts parsed successfully. Windows PowerShell 5.1 `Setup.ps1 -CheckOnly` passed against an existing Win64 game/UE4SS installation without installing or changing game files.
- PE export/import tables inspected without executing native functions: all 42 required symbols present across the native and sensory DLLs; dependencies are Windows system libraries.
- The native build and targeted restoration-deadline regression passed, including 92 native service contracts. The focused thermal real-run fixture passed 10 cases and extinction/wire fixture passed five cases. These are injected/offline tests, not live gameplay.
- Installer, setup and uninstaller fixture checks passed on the matching runtime and installation scripts before final packaging; they exercised isolated test installations.

## Automated suite is not fully passing

The qualified Lua inventory run reported **209 passed, 37 failed and five skipped suites**. The stock `Test.ps1` runner also needs fixture arguments supplied for several tests; its unmodified invocation is not a passing full-suite result.

Four failing thermal fixtures were examined. Two use a vision mock missing the current `applied()` method. A regional-census fixture expects superseded scheduling flags. A captured-cleanup fixture requires a captured/unleased boundary outside a pending coroutine, whereas the current scheduler exposes that boundary only inside the pending continuation. Tests were not changed to make these results pass. In particular, the 14 cleanup scenarios blocked by that shared fixture remain unvalidated. Other failing suites have not all been classified or resolved.

## Live limitations

White distant terrain/areas remain unresolved. Long live soak testing and thermal re-entry after repeated flights have not been completed for this final package. Adaptive loading may reduce applied coverage under memory pressure. No universal FPS, crash, compatibility or stability guarantee is claimed. WinGDK installation and Vortex installation are unverified; this installer targets Win64.

## Кратко по-русски

Комплект, хеши, синтаксис и установочный preflight проверены без установки в игру. Полный набор Lua-тестов не зелёный: **209 прошли, 37 завершились ошибкой, пять пропущены**. Четыре thermal fixture требуют обновления под текущие контракты; 14 сценариев очистки, заблокированных общей подготовкой, остаются непроверенными. Повторные полёты, thermal re-entry, длительная стабильность и белые дальние участки не объявляются исправленными.
