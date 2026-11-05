# RC3 feature description verification

Scope: source/document review for the RC3 publication dated 2026-11-05. This is evidence that a feature is implemented or exposed in the current source, not a fresh live-game acceptance test. No gameplay, performance or universal stability claim is made by this document. Repository-relative references below are suitable for public source review.

| Description claim | Source evidence | Publication wording / limit |
| --- | --- | --- |
| Optional assembly dynamics | mod/Scripts/aircraft_physics.lua:1; mod/Scripts/aircraft_profile_fields.inc | SI-unit mass/geometry, diagonal inertia approximation, motor torque and contact response; omits products of inertia, propeller gyroscopic forces and structural flex. |
| Three ready builds | mod/Scripts/aircraft_profiles.lua:106; src/aircraft_ui.h:288; mod/Scripts/pda_text.lua:18 | 3-inch 350 g / 4S 850 mAh; 5-inch 650 g / 6S 1500 mAh; 7-inch 920 g / 6S 3000 mAh. Illustrative assemblies, not commercial-kit measurements. |
| Full custom profile and persistence | mod/Scripts/aircraft_profiles.lua; src/aircraft_profile.h; src/aircraft_ui.h; src/aircraft_restart_test.cpp | Complete data-only profiles, import/export and saved selection. Does not imply real aircraft certification. |
| Legacy / Actual / Betaflight rates | mod/Scripts/rates.lua:10; src/aircraft_ui.h:279; mod/Scripts/pda_model.lua:424 | Axis rates/expo/limits and graph; ZoneFPV rate transfer and one supported CLI rate profile. Arbitrary CLI commands are not executed. |
| OSD Studio | mod/Scripts/pda_osd.lua:4,11,73,280,417 | 15 indicators, search/groups, preview, inspector, drag movement/size, four profile slots and layout import/export. Three slots have ready presets; fourth is custom. |
| Wind and separate control/video links | mod/Scripts/aircraft_profile_fields.inc; mod/Scripts/pda_model.lua:399 | Steady/vertical/gust wind and independent link range/loss/recovery settings. No measured radio-hardware model is claimed. |
| Adaptive world/render/foliage coverage | mod/Scripts/world_distance.lua:2,260,331; mod/Scripts/pda_model.lua:201 | Requested/applied coverage can differ; memory and admission gates can reduce or defer distance. Does not establish white distant terrain fixed. |
| EngineTick-only native work | mod/Scripts/main.lua:1208; DEPENDENCIES.md:11; RC3_PREVIEW_RU.md | Require a compatible UE4SS EngineTick API/hook. Avoid claiming all first-open hitches removed. |
| Thermal release Deadline retry correction | src/native_thermal_service.cpp:1151; src/native_thermal_service_test.cpp:899 | release-only Deadline result is false rather than JSON null, matching authenticated Lua retry. Same failure and ownership ledger are retained; non-Deadline and unrelated operations do not gain retry permission. |
| Retained combat and collection | README.md; mod/Scripts/artifact_settings.lua | Kamikaze / grenade-drop / combined, RGD-5 or F-1, 1–20 or unlimited, configurable 0.5–10 m artifact reach. These are retained capabilities, not first introduced by RC3. |
| Retained vision/scanner | mod/Scripts/vision_modes.lua; mod/Scripts/vision.lua; mod/Scripts/scan_overlay.lua; mod/Scripts/pda_text.lua:623 | Night/thermal palettes, loaded NPC/mutant/anomaly brackets/distances and faction icons. Does not assert every NPC or repeated-flight thermal issue is solved. |
| Retained battery and controller tools | mod/Scripts/battery.lua; README.md | Optional LiPo approximation, calibration, button/CH assignments with Toggle/Hold. No newly completed physical-controller qualification is claimed. |
| Installer target and dependency | Setup.ps1:6,44; DEPENDENCIES.md; SITE_INSTALL.md | Win64 game layout, separately installed compatible UE4SS, EngineTick hook/API, complete matching payload and manifest. WinGDK not supported by installer. |

## Required known issues in all public drafts

- White distant terrain/areas have not been proven fixed.
- Adaptive draw/loading coverage decreases under memory pressure while retaining the requested choice; absence of geometry/collision is not guaranteed away.
- Long live soak testing and thermal vision after repeated FPV flights have not been established fixed or fully validated.
- RC3 must remain labelled prerelease / release candidate, not stable.
- No private filesystem paths, logs, account details or internal build-folder names are included in the release descriptions.

## Validation scope

These drafts do not invent test counts or claim a new live test. Final automated build/package checks and matching uploaded hashes must be taken from the publication verification produced for this exact RC3 payload. Existing RC3 preview notes describe earlier local checks and cannot be presented as fresh proof for the final published package.
