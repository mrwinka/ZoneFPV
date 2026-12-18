# Requirements / dependencies

**UE4SS is not included. Install a compatible build separately and enable the EngineTick hook.**

**UE4SS не входит в комплект. Установите совместимую сборку отдельно и включите хук EngineTick.**

[ZoneFPV 0.3.0 RC 4.2](https://github.com/mrwinka/ZoneFPV/releases/tag/v0.3.0-rc4.2) · [OSD & camera](README.md#en-features) · [OSD и камера](README.md#features)

- Windows 10/11 x64 and the PC version of S.T.A.L.K.E.R. 2.
- A game-version-compatible UE4SS runtime and loader installed in `Stalker2/Binaries/Win64/ue4ss`.
- A transmitter in USB Joystick mode or gamepad exposed through DirectInput, XInput or WinMM.

ZoneFPV's installer copies only its own mod. UE4SS, proxy DLLs, engine signatures and compatibility patches are not bundled or replaced. The input helper is statically linked; end users do not need Visual Studio or Python.

## Game-thread compatibility

The current 0.3.0 RC 4.2 runtime explicitly requests `ExecuteInGameThread(callback, EGameThreadMethod.EngineTick)`. It requires a compatible UE4SS build exposing that API and an enabled EngineTick hook. The tested runtime's ProcessEvent dispatcher can enter Lua from async loading workers, so ZoneFPV does not fall back to ProcessEvent when EngineTick is unavailable.

The installer checks the complete release manifest and preserves your `UE4SS-settings.ini` byte-for-byte. If `[Hooks] HookEngineTick` is explicitly disabled, invalid or duplicated, installation/preflight stops before changing game files. Use the instructions for your exact UE4SS build to enable the hook. The configured default dispatch method and other hooks remain yours; changing the default to ProcessEvent is not a ZoneFPV workaround. An absent setting uses the runtime's own defaults and still needs an in-game compatibility check.

The older 0.2.0 compatibility reports concerned a different scheduler and are not validation of this RC 4.2 runtime or a newer game update. UE4SS, loaders and compatibility patches are not bundled.

## Runtime links

- [UE4SS upstream](https://github.com/UE4SS-RE/RE-UE4SS)
- [UE4SS releases](https://github.com/UE4SS-RE/RE-UE4SS/releases)
- [Legacy STALKER 2 compatibility fix](https://www.nexusmods.com/stalker2heartofchornobyl/mods/2341): use only for game versions explicitly supported on that page.

Different game updates can need different runtime builds, settings or signatures. These links are not instructions to combine all compatibility fixes. Existing working installations do not need their runtime replaced just to update ZoneFPV.

## Controllers and display

Eight DirectInput axes (including sliders) are supported. Initial profiles include Xbox, DualSense, DualShock 4 and several radio layouts. USB/Bluetooth, adapters, Steam Input and custom radio channel mappings can expose different devices/axes; select one interface and verify directions. Physical DualShock 4 testing is pending.

Borderless/windowed play is recommended for the native OSD. The bridge uses background/nonexclusive input. Game focus changes pause FPV controls/audio without ending the session; stale or disconnected input still ends FPV.

## Ограничения совместимости

Нужен UE4SS именно для вашей версии игры, с API `EGameThreadMethod.EngineTick` и включённым хуком EngineTick. Текущий RC 4.2 явно выбирает этот метод и не переходит на ProcessEvent при ошибке. Установщик сверяет весь комплект по манифесту, сохраняет настройки UE4SS без изменений и останавливается при явно выключенном, некорректном или дублирующемся `[Hooks] HookEngineTick`. Включите хук по инструкции к своему runtime; остальные хуки и метод по умолчанию установщик не меняет. Старые отчёты о совместимости 0.2.0 относятся к другой реализации. Старый патч 2341 подходит только к указанным на его странице версиям. Готовые профили контроллеров требуют проверки направлений; настоящий DS4 ещё не проверен.
