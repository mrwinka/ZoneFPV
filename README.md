# ZoneFPV

Fly an FPV drone with a USB transmitter or gamepad. Explore the Zone, scan nearby targets, collect artifacts and choose equipment for reconnaissance or combat.

**Current version: 0.3.0 RC4 — prerelease / release candidate.** Download the attached **`ZoneFPV-0.3.0-RC4-smooth-flight.zip`** from [the RC4 release](https://github.com/mrwinka/ZoneFPV/releases/tag/v0.3.0-rc4). The automatic Source code archives are intended for development. Earlier releases remain in the release history.

[Русский](README_RU.md) · [Downloads](https://github.com/mrwinka/ZoneFPV/releases) · [RC4 changes](#rc4-highlights) · [Installation](#requirements-and-installation) · [Limits and support](#limits-and-support)

## RC4 highlights

- Smoother camera motion between physics steps. Removed a repeated search for unused radiation materials that caused periodic stutters.
- Improved distant terrain around the Cordon and the Chornobyl plant. Detailed geometry depends on streaming capacity.
- F6 and the PDA now have separate durability settings for radiation effects with Geiger audio and radiation damage to the drone. Both default to off. Damage requires drone durability.
- Flight starts while thermal vision initializes. Switching palettes reuses the camera material. Rain effects recover after weather changes.

Short pauses can still occur when entering or leaving FPV.

## Features

- **Flight:** Acro, self-levelling Angle and reversible-thrust 3D; adjustable speed and camera tilt, collision response and drone audio.
- **Drone builds and physics:** optional build dynamics account for the mass, dimensions and placement of the body, battery and camera when calculating centre of mass and rotational inertia. Configure motor response, torque limits, propeller size, drag, friction and impact response.
- **Build profiles:** ready configurations for a **3-inch cinewhoop — 350 g, 4S 850 mAh**, **5-inch freestyle — 650 g, 6S 1500 mAh**, and **7-inch long-range drone — 920 g, 6S 3000 mAh**. Create, save, import and export a complete custom build. Switching presets preserves your custom profile. These are illustrative in-game configurations.
- **Rate tuning:** **Legacy, Actual and Betaflight** models with separate roll, pitch and yaw settings, expo, limits and a response-curve graph. Import/export ZoneFPV rates or import one supported Betaflight CLI rate profile independently of the rest of the build.
- **OSD Studio:** a searchable, grouped library of **15 indicators**, a central preview and a property inspector. Select, move and resize elements; adjust visibility, fonts, colours and crosshairs. **Four layout slots** include free-flight, reconnaissance and minimal presets plus a custom slot. Layouts support import/export.
- **PDA and F6 settings:** the settings menu is available through **F6** and **PDA → ZoneFPV**, with shared preferences. The five main groups are Flight, Image, Equipment, World and signal, and Settings. Device selection, calibration and button assignments open directly inside the PDA. RC3 updates the PDA integration.
- **Controllers and assignments:** USB Joystick transmitters and gamepads exposed through **DirectInput, XInput or WinMM**, controller profiles and four-axis calibration. Assign keyboard keys, mouse buttons, controller buttons or radio channels (**CH**), with **Toggle/Hold** behaviour.
- **Combat drones:** unarmed, kamikaze, grenade-drop or combined **grenade drop + kamikaze**. Configure the impact-speed threshold and explosion power. Drop activated **RGD-5 or F-1** grenades with **1–20 or unlimited charges**; holding the action repeats the drop at intervals, and remaining ammunition is shown in flight.
- **Vision:** **Night Vision** and thermal palettes including **White Hot, Black Hot, Rainbow, Ironbow, Lava, Graded Fire, Fusion, Red Hot / High Contrast, Arctic and Sepia**, plus independent analog-camera effects. RC3 revises thermal processing and restoration of materials when the effect is disabled; repeated-flight limitations are listed below.
- **Lower camera and flashlight:** a body-mounted downward camera with Toggle/Hold control, a separate downward crosshair and a hidden horizon in downward view. Enable the flashlight in settings and operate it through its assigned button.
- **Artifact collection:** collect the nearest artifact within a configurable **0.5–10 m** reach. Holding the action repeats collection attempts as you approach.
- **Scanner:** configurable brackets and distances for loaded NPCs, mutants and anomalies, with faction icons for NPCs. Scanning uses targets already loaded by the game.
- **Battery simulation:** optional LiPo simulation with **300–20000 mAh** capacity and **2–8S** packs. Consumption, pack mass, voltage sag/recovery and temperature affect flight. Telemetry shows charge, voltage, current, used mAh and LOW/LAND warnings. A new flight starts with a full pack; **F9 preserves remaining charge**, and menus/focus pauses do not drain it.
- **Wind and radio links:** configure steady and vertical wind, gusts, and independent **control-link** and **video-link** range, loss and recovery settings.
- **World controls:** adjust weather, time, world freeze and loading distance. RC3 reworks world, rendering and distant-vegetation coverage with memory checks and gradual application. Requested distance and actually applied coverage can differ.

**Interface languages:** English, Russian, Ukrainian, Polish and German. Some new advanced settings may still use English labels.

## RC3 changes from RC2

- Added detailed drone build and flight physics settings, 3-inch / 5-inch / 7-inch profiles, and complete build import/export.
- Expanded rate tuning with Legacy, Actual and Betaflight models, response-curve graphs and rate-settings transfer.
- Redesigned OSD Studio with 15 indicators, search, preview, drag-and-drop positioning, resizing, fonts, colours, four layout slots and layout import/export.
- Added wind and gusts, with separate range, loss and recovery settings for the control and video links.
- Reworked world and distant-vegetation loading with available-memory checks and gradual application of coverage settings.
- Updated PDA integration, thermal processing and restoration of materials when thermal vision is disabled.

Combat modes, artifact collection, the scanner, battery simulation, button/CH assignments and shared PDA/F6 settings remain available from earlier releases. The changes above describe the additions and revisions in RC3.

## Requirements and installation

Requires **Windows 10/11 x64**, the **Win64 PC build** of S.T.A.L.K.E.R. 2, and a separately installed **game-compatible UE4SS runtime**. This installer does **not support WinGDK / Microsoft Store layouts**.

1. Install UE4SS compatible with your exact game update. RC4 requires **EngineTick API support and an enabled EngineTick hook**.
2. Close the game. Extract the complete **ZoneFPV-0.3.0-RC4-smooth-flight.zip** and run **Setup.cmd**. Select the game folder if prompted.
3. Update the matching **Lua, EXE, DLL and PAK/UCAS/UTOC files together**, then restart the game.
4. Connect your transmitter in **USB Joystick** mode or connect a gamepad. Load a save, open **PDA → ZoneFPV** or **F6 → Settings → Controller**, select the device, check stick directions and calibrate.
5. Defaults: **F6 — settings; F8 — enter/leave FPV; F9 — return to launch**. Lower throttle in Acro/Angle or centre it in 3D before entering FPV. Close the menu/PDA to fly.

The installer checks the release manifest, preserves settings, calibration and layouts, and backs up the previous mod. Players need no compiler or Python. UE4SS and compatibility patches are installed separately; the installer preserves UE4SS settings and other mods. See the included README and DEPENDENCIES files for this package's installation and runtime requirements.

**On GitHub, download the attached installer ZIP from Releases; on Nexus Mods, use Manual download.** Extract the complete archive and run **Setup.cmd**. **Vortex installation is untested.** The automatic GitHub Source code archives are for development.

## Limits and support

**RC4 remains a release candidate.**

- **White distant terrain/areas remain a known issue; a complete fix has not been confirmed.**
- Under memory pressure, adaptive loading can reduce the **actually applied distance** while retaining your requested setting. Increased range costs memory and streaming work; loading controls cannot guarantee that missing geometry, vegetation or collision will appear.
- **Thermal vision after repeated FPV flights and stability over long sessions remain incompletely validated.** The thermal changes do not establish that every restoration problem is fixed. Performance and stability still depend on the scene, settings and mod combination.
- Build physics, battery behaviour and radio-link behaviour are approximations. **Alternative FPV** retains reduced remote simulation.
- Use a UE4SS build compatible with your exact game update. Controller profiles still require direction and calibration checks; physical DualShock 4 testing is pending.
- Borderless/windowed play is recommended for the external OSD.

For bug reports, include your **game, UE4SS and ZoneFPV versions**, drone profile, flight mode, relevant settings, other installed mods, reproduction steps, **UE4SS.log** and **performance.txt**. A screenshot or video is useful for visual issues.

To uninstall, close the game and use **Uninstall.ps1** from the extracted installer, supplying your game folder through its **GameRoot** parameter.

[GitHub releases / download mirror](https://github.com/mrwinka/ZoneFPV/releases) · [Nexus Mods](https://www.nexusmods.com/stalker2heartofchornobyl/mods/2799) · [Public source code](https://github.com/mrwinka/ZoneFPV)

## Building from source

This source snapshot includes the Lua runtime, C++ sources for the input helper, native game bridge and sensory gate, MinHook, build/install scripts, tests, and the mod's authored thermal assets and tooling. Native sources are in `src`, Lua runs from `mod/Scripts`, and thermal authoring/support code is under `tools/thermal-material`. Some authoring scripts and historical test fixtures are intentionally kept under `build`.

**Source provenance and scope:** see [`SOURCE_SNAPSHOT.txt`](SOURCE_SNAPSHOT.txt). The snapshot is based on the saved RC3 source revision. All 98 runtime Lua modules and the 146 non-EXE/DLL entries in the release manifest match the distributed RC3 installer. The public source package excludes `ZoneFPVInput.exe`, `ZoneFPVNative.dll` and `ZoneFPVSensory.dll`. A byte-identical rebuild of all distributed binaries from this source snapshot has not been independently established.

The original `v0.3.0-rc3` release tag was created before this source publication and points to the earlier repository tree. Use this updated source tree for RC3 development; the attached **ZoneFPV-0.3.0-RC4-smooth-flight.zip** remains the installer for players.

### Native components

Install **Visual Studio C++ Build Tools with MSVC x64 and the Windows SDK**, then run PowerShell from the source checkout:

```powershell
.\Build.ps1
.\Native-Build.ps1
.\Sensory-Build.ps1
```

- `Build.ps1` builds and copies `mod/ZoneFPVInput.exe`.
- `Native-Build.ps1` builds `ZoneFPVNative.dll`, runs its included native checks and copies the DLL into `mod`.
- `Sensory-Build.ps1` builds and copies `mod/ZoneFPVSensory.dll`. Its checked-in `src/sensory_profile.h` targets the qualified RC3 game executable; it is not a universal profile for other game updates.

`Native-Build.ps1` and `Sensory-Build.ps1` accept `-NoStage` to leave the existing DLLs in `mod` unchanged. These scripts do not install UE4SS or rebuild the thermal content containers.

### Thermal content and packaging

The source package includes the mod's thermal HLSL, Python/PowerShell authoring and packaging tools, authored `.uasset` files, and the matching cooked containers in `packages`. Rebuilding those containers requires an external **Zone Kit / UE 5.5 SDK**, its editor-scripting environment, and local configuration. The historical cook/packaging workflow also used absolute paths and private plans, receipts and inventories that are not distributed. It therefore needs adaptation and new local SDK inputs; a portable, one-command reproduction of the historical package is not provided.

Keep Lua, native binaries and content containers from the same release together. `Release-Payload.json` records hashes for the published installer. Newly built binaries may have different hashes, so a newly assembled distribution needs a corresponding manifest; the source checkout alone is not a ready-to-install release.

### Tests and validation

Available test entry points include:

```powershell
.\Test.ps1 -LuaPath 'C:\path\to\lua.exe'
.\Test-Native.ps1
.\Test-ThermalRuntime.ps1
.\tests\installer_test.ps1
```

Lua tests require **Lua 5.4**, supplied separately; native tests require **MSVC**. Installer tests require a complete payload matching `Release-Payload.json`, including the three native binaries omitted from this source archive. Several Lua suites require fixture arguments. Four tests depend on private aircraft/input/calibration captures that are excluded; their names are listed in `SOURCE_SNAPSHOT.txt`.

[`VALIDATION.md`](VALIDATION.md) records the existing checks and limitations for the RC3 installer. It reports **209 passed, 37 failed and 5 skipped** in the qualified Lua inventory run; the full suite is not passing. Those are historical package results, not a new test run of this source publication. Some fixtures require additional arguments or updates.

Offline tests and package checks do not validate every game scene, physical controller, repeated-flight thermal behaviour or FPS result.

## Licensing

ZoneFPV code is MIT; see [`LICENSE.txt`](LICENSE.txt). The included Betaflight OSD font is separately licensed under **GPL-3.0-or-later**; its files and licence are in `mod/fonts`. MinHook has its own included licence. UE4SS and third-party compatibility patches are installed separately.
