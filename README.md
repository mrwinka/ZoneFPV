# ZoneFPV

<a id="english"></a>

**English** · [Русский ↓](#russian)

Fly an FPV drone in S.T.A.L.K.E.R. 2 with a USB radio transmitter or gamepad. Explore the Zone from above, scan your surroundings and collect artifacts. Start with a preset or tune a build to suit your flying style.

**0.3.0 RC 4.2** · Release candidate for Windows x64

[Download ZoneFPV-0.3.0-RC4.2.zip](https://github.com/mrwinka/ZoneFPV/releases/download/v0.3.0-rc4.2/ZoneFPV-0.3.0-RC4.2.zip) · [Nexus Mods](https://www.nexusmods.com/stalker2heartofchornobyl/mods/2799?tab=files) · [Release history](https://github.com/mrwinka/ZoneFPV/releases)

[What’s new](#en-changes) · [Installation](#en-install) · [Features](#en-features) · [Known issues and support](#en-support) · [Building from source](#en-build)

<a id="en-changes"></a>
## What’s new in 0.3.0 RC 4.2

- **Returning from FPV.** Improved ground checks reduce the risk of your character falling through the terrain when you leave FPV.
- **Draw distance.** Improved how the mod handles changes during flight. The effective distance can still fall short of your setting when memory is limited.
- **Mouse wheel support.** Scroll through long lists and settings panels in the PDA and F6 menus.
- **Drone destruction.** Fixed an issue where a drone in Kamikaze or Combined mode could disappear without an explosion when its health reached zero, including from radiation damage.
- **OSD editor.** All 12 color names and the RSSI label are now localized in all five interface languages.

### Highlights from RC 4 and RC 4.1

Camera movement is smoother between physics updates. Earlier updates improved armor rendering, transitions into and out of FPV, and distant terrain near Cordon and the Chornobyl Nuclear Power Plant. You can start flying while thermal vision initializes. The PDA and F6 menus have separate settings for radiation effects with Geiger counter audio and radiation damage to the drone.

<a id="en-install"></a>
## Installation and first flight

You’ll need **Windows 10 or 11 x64**, the **Win64 PC version of S.T.A.L.K.E.R. 2** and a **UE4SS** build compatible with your game update. The installer does not support WinGDK or Microsoft Store installations. Vortex installation is untested.

1. UE4SS is not included. Install it separately. Make sure your build supports the EngineTick API and the EngineTick hook is enabled.
2. Close the game. Download **ZoneFPV-0.3.0-RC4.2.zip** from Assets on the [GitHub release page](https://github.com/mrwinka/ZoneFPV/releases/tag/v0.3.0-rc4.2) or choose Manual download on Nexus Mods. GitHub’s Source code archives are for developers.
3. Extract the entire ZIP and run **`Setup.cmd`**. Select your game folder if prompted.
4. Connect your gamepad or put your transmitter in USB joystick mode. Launch the game and load a save.
5. Open **PDA → ZoneFPV** or **F6 → Settings → Controller**. Select your device, calibrate all four axes and check the direction of each stick.
6. Lower the throttle fully in Acro or Angle mode, or center it in 3D mode. Close the menu and PDA, then press **F8**.

| Default key | Action |
|---|---|
| F6 | Open settings |
| F8 | Enter FPV or return to your character |
| F9 | Return the drone to its launch point with the remaining battery charge |

**Updating an existing installation?** Install the complete package from one release. The installer verifies the files against the manifest, backs up the previous version and preserves settings, calibration and OSD layouts. Players do not need Python or a compiler. Install UE4SS and any compatibility patches separately.

<a id="en-features"></a>
## Features

### Flight and controls

- **Acro, Angle and 3D.** Choose free rotation, self-leveling or reversible thrust. Adjust speed, camera tilt, collision response and motor sound.
- **Drone builds.** Start with a 3-inch Cinewhoop, a 5-inch Freestyle or a 7-inch long-range preset. Import and export complete builds. Optional build physics uses component mass, dimensions and placement to calculate the center of mass and inertia.
- **Stick response.** Choose Legacy, Actual or Betaflight rates with independent roll, pitch and yaw curves. Use the graph to fine-tune expo and angular speed limits.
- **Controllers.** DirectInput, XInput and WinMM support, device profiles, four-axis calibration and action bindings for buttons and channels.

### Camera and interface

- **PDA and F6** share the same settings. The interface is available in English, Russian, Ukrainian, Polish and German.
- **OSD editor.** Search 15 indicators, move and resize them in the preview, and choose a font and color. Save up to four layouts or import and export them.
- **Night vision and thermal imaging.** Thermal palettes include White Hot, Black Hot, Rainbow, Ironbow, Lava, Graded Fire, Fusion, Red Hot / High Contrast, Arctic and Sepia. Analog camera effects are independent. The PDA and F6 menus offer Night Vision and 10 thermal palettes. NIR, SWIR and IR LED are internal identifiers. Saved selections for these three map to Night Vision in RC 4.2.
- **Downward camera and flashlight.** The downward view has its own crosshair and hides the artificial horizon. Switch views with a toggle or hold a button.

### Exploring the Zone

- **Scanner.** Mark NPCs, mutants and anomalies already loaded by the game. See distances and NPC faction icons.
- **Artifact collection.** Adjust the pickup range from 0.5 to 10 m. Hold the assigned button to retry collection as you approach.
- **Equipment.** Choose unarmed reconnaissance, Kamikaze, Grenade Drop or Combined mode.
- **World settings.** Change the weather and time of day, freeze world time and adjust how far away objects and vegetation load.

### Battery, wind and radio link

- **LiPo simulation** supports 300–20,000 mAh batteries in 2S–8S configurations. The model accounts for battery mass, temperature, voltage sag and recovery. The OSD shows remaining charge, voltage, current, capacity used and LOW/LAND warnings.
- Each new flight starts with a full battery. F9 preserves the remaining charge. The battery stops draining during menu and focus-loss pauses.
- Adjust steady wind, vertical wind and gusts. Configure range, signal loss and recovery separately for the control and video links.

<a id="en-support"></a>
## Known issues and support

**0.3.0 RC 4.2 is still a release candidate.**

- White patches may still appear on distant terrain. A complete fix has yet to be confirmed.
- Detailed geometry and vegetation load gradually. Compare your requested distance with the effective value. Increasing the range uses more memory and may lower frame rates.
- Brief pauses can occur when entering or leaving FPV. Thermal vision across repeated flights and stability during long sessions still need more testing.
- Build physics, battery behavior and radio links are approximations. Alternative FPV limits simulation of distant objects.
- Physical DualShock 4 testing has been limited. Borderless or windowed mode is recommended for the external OSD.

**Reporting a bug.** Open the [Bugs tab on Nexus Mods](https://www.nexusmods.com/stalker2heartofchornobyl/mods/2799?tab=bugs). Include your game, UE4SS and ZoneFPV versions, drone build, flight mode, relevant settings and other installed mods. Describe how to reproduce the issue and attach the relevant section of `UE4SS.log`. For draw distance issues, include a screenshot showing the requested and effective values.

**Uninstalling.** Close the game and run `Uninstall.ps1` from the extracted installer. Pass your game folder to the `-GameRoot` parameter.

<a id="en-build"></a>
## Building from source

Use [the source tagged v0.3.0-rc4.2](https://github.com/mrwinka/ZoneFPV/tree/v0.3.0-rc4.2). The notes in `SOURCE_SNAPSHOT.txt` describe the original RC3 snapshot.

Install **Visual Studio C++ Build Tools with MSVC x64 and the Windows SDK**. Open PowerShell in the repository root and run

```powershell
.\Build.ps1
.\Native-Build.ps1
.\Sensory-Build.ps1
```

These scripts build `ZoneFPVInput.exe`, `ZoneFPVNative.dll` and `ZoneFPVSensory.dll` respectively and copy them into `mod`. Both DLL build scripts accept `-NoStage` to leave the existing DLLs in place. Check that `src/sensory_profile.h` matches your game build.

### Thermal content and packaging

The native build scripts do not install UE4SS or rebuild thermal assets. Keep Lua files, executables, DLLs and PAK/UCAS/UTOC containers from the same release together. Use the manifest from the same ZIP or source revision as your files. Locally compiled binaries may have different hashes.

### Tests

Lua tests require **Lua 5.4**. Native tests require **MSVC**. Installer tests require a complete package matching the manifest.

```powershell
.\Test.ps1 -LuaPath 'C:\path\to\lua.exe'
.\Test-Native.ps1
.\Test-ThermalRuntime.ps1
.\tests\installer_test.ps1
```

The RC3 results in `VALIDATION.md` apply to that release. Automated checks cannot cover every game scene, physical controller or extended flight session.

## Licensing

ZoneFPV code is available under the [MIT license](https://github.com/mrwinka/ZoneFPV/blob/v0.3.0-rc4.2/LICENSE.txt). The Betaflight OSD font is licensed separately under GPL-3.0-or-later. Its files and license are in `mod/fonts`. MinHook includes its own license.

---

<a id="russian"></a>

# ZoneFPV — Русский

[English ↑](#english) · **Русский**

Управляйте FPV-дроном в S.T.A.L.K.E.R. 2 с USB-передатчика или геймпада. Исследуйте Зону с воздуха, сканируйте окрестности и собирайте артефакты. Подберите готовую сборку или настройте дрон под свой стиль полёта.

**0.3.0 RC 4.2** · Релиз-кандидат для Windows x64

[Скачать ZoneFPV-0.3.0-RC4.2.zip](https://github.com/mrwinka/ZoneFPV/releases/download/v0.3.0-rc4.2/ZoneFPV-0.3.0-RC4.2.zip) · [Nexus Mods](https://www.nexusmods.com/stalker2heartofchornobyl/mods/2799?tab=files) · [История версий](https://github.com/mrwinka/ZoneFPV/releases)

[Что нового](#changes) · [Установка](#install) · [Возможности](#features) · [Ограничения и поддержка](#support) · [Сборка из исходников](#build)

<a id="changes"></a>
## Что нового в 0.3.0 RC 4.2

- **Возврат из FPV.** Улучшена проверка поверхности под персонажем при выходе из режима дрона. Это снижает риск провалиться под землю.
- **Дальность прорисовки.** Улучшена обработка изменений дальности во время полёта. Если памяти недостаточно, фактическая дальность по-прежнему может быть ниже выбранной.
- **Прокрутка колёсиком.** В КПК и меню F6 теперь можно прокручивать длинные списки и панели с настройками.
- **Уничтожение дрона.** Исправлен случай, когда в режиме камикадзе или комбинированном режиме дрон исчезал без взрыва при потере последней единицы прочности, например от радиации.
- **Редактор OSD.** Названия всех 12 цветов и пояснение к RSSI переведены на все пять языков интерфейса.

### Из предыдущих обновлений RC 4 и RC 4.1

Камера движется плавнее между шагами симуляции. Улучшены отображение брони персонажа, переходы в режим FPV и обратно, а также прорисовка дальнего ландшафта у Кордона и ЧАЭС. Полёт можно начать, пока инициализируется тепловизор. В КПК и F6 эффекты радиации со звуком счётчика Гейгера и урон дрону от радиации настраиваются отдельно.

<a id="install"></a>
## Установка и первый полёт

Понадобятся **Windows 10 или 11 x64**, версия **S.T.A.L.K.E.R. 2 для ПК (Win64)** и совместимая с вашей версией игры сборка **UE4SS**. Установщик не поддерживает WinGDK и Microsoft Store. Установка через Vortex не проверялась.

1. UE4SS не входит в комплект. Установите его отдельно. Убедитесь, что сборка поддерживает API EngineTick и хук EngineTick включён.
2. Закройте игру. Скачайте **ZoneFPV-0.3.0-RC4.2.zip** из раздела Assets на [странице релиза](https://github.com/mrwinka/ZoneFPV/releases/tag/v0.3.0-rc4.2) или выберите Manual download на Nexus Mods. Архивы Source code предназначены для разработчиков.
3. Полностью распакуйте ZIP и запустите **`Setup.cmd`**. Если установщик запросит путь, укажите папку игры.
4. Подключите геймпад или переведите передатчик в режим USB-джойстика. Запустите игру и загрузите сохранение.
5. Откройте **КПК → ZoneFPV** или **F6 → Настройки → Контроллер**. Выберите устройство, откалибруйте оси и проверьте направление стиков.
6. В режимах Acro и Angle опустите стик газа до минимума, в 3D установите его по центру. Закройте меню и КПК, затем нажмите **F8**.

| Клавиша по умолчанию | Действие |
|---|---|
| F6 | Открыть настройки |
| F8 | Войти в FPV или вернуться к персонажу |
| F9 | Вернуть дрон к точке старта с оставшимся зарядом |

**При обновлении** устанавливайте весь комплект из одного релиза. Установщик проверяет файлы по манифесту, создаёт резервную копию предыдущей версии и сохраняет настройки, калибровку и раскладки OSD. Игрокам не нужны Python и компилятор. UE4SS и патчи совместимости устанавливаются отдельно.

<a id="features"></a>
## Возможности

### Полёт и управление

- **Acro, Angle и 3D.** Свободное управление, самовыравнивание или реверсивная тяга. Настраиваются скорость, наклон камеры, реакция на столкновения и звук моторов.
- **Готовые сборки.** 3-дюймовый Cinewhoop, 5-дюймовый Freestyle и 7-дюймовый дальнолёт. Можно импортировать и экспортировать сборки. Дополнительная модель физики учитывает массу, габариты и расположение компонентов при расчёте центра масс и инерции.
- **Отклик стиков.** Модели Legacy, Actual и Betaflight с отдельными кривыми для крена, тангажа и рыскания. Настраивайте экспоненту и пределы угловой скорости по графику.
- **Контроллеры.** Поддерживаются DirectInput, XInput и WinMM, профили устройств, калибровка четырёх осей и назначение действий на кнопки и каналы.

### Камера и интерфейс

- **КПК и F6** используют общие настройки. Интерфейс доступен на русском, украинском, английском, польском и немецком языках.
- **Редактор OSD.** Выберите один из 15 показателей через поиск, настройте положение и размер на предпросмотре, задайте шрифт и цвет. Доступны четыре слота раскладок, импорт и экспорт.
- **Ночное видение и тепловизор.** Палитры White Hot, Black Hot, Rainbow, Ironbow, Lava, Graded Fire, Fusion, Red Hot / High Contrast, Arctic и Sepia. Эффекты аналоговой камеры включаются отдельно. В КПК и F6 доступны ночное видение и 10 палитр тепловизора. NIR, SWIR и IR LED остались в коде как внутренние идентификаторы. В RC 4.2 этим значениям в старых настройках соответствует ночное видение.
- **Нижняя камера и фонарь.** Для вида вниз предусмотрено отдельное перекрестие, искусственный горизонт скрывается. Камеру можно переключать нажатием или удержанием кнопки.

### Исследование Зоны

- **Сканер** отмечает загруженных игрой персонажей, мутантов и аномалии. Показывает расстояние до них и значки группировок у персонажей.
- **Сбор артефактов.** Радиус настраивается от 0,5 до 10 м. Удерживайте назначенную кнопку, чтобы повторять попытки сбора при приближении.
- **Снаряжение.** Доступны разведывательный режим без вооружения, камикадзе, сброс гранат и комбинированный режим.
- **Окружение.** Меняйте погоду и время суток, останавливайте время в игровом мире и регулируйте дальность загрузки объектов и растительности.

### Батарея, ветер и связь

- **Модель LiPo** поддерживает батареи ёмкостью от 300 до 20 000 мА·ч и конфигурации от 2S до 8S. Учитываются масса, температура, просадка и восстановление напряжения. OSD показывает заряд, напряжение, ток, расход и предупреждения LOW/LAND.
- Новый полёт начинается с полной батареей. При возврате по F9 остаток заряда сохраняется. Во время паузы в меню или при потере фокуса заряд не расходуется.
- Настраиваются постоянный и вертикальный ветер, порывы, а также дальность, потеря и восстановление сигнала отдельно для управления и видео.

<a id="support"></a>
## Ограничения и поддержка

**0.3.0 RC 4.2 остаётся релиз-кандидатом.**

- Вдали могут оставаться белые участки ландшафта. Полное устранение проблемы пока не подтверждено.
- Детальная геометрия и растительность подгружаются постепенно. Сверяйте выбранное значение с фактически применённым. Увеличение дальности повышает расход памяти и может снизить FPS.
- При входе в FPV и возвращении к персонажу возможны короткие паузы. Стабильность тепловизора при повторных полётах и длительных игровых сессиях проверена не во всех сценариях.
- Физика сборки, батарея и радиосвязь моделируются приближённо. В режиме Alternative FPV симуляция удалённых объектов ограничена.
- Проверка с физическим DualShock 4 ограничена. Для внешнего OSD рекомендуется оконный режим или окно без рамки.

**Как сообщить об ошибке.** В разделе Bugs на [Nexus Mods](https://www.nexusmods.com/stalker2heartofchornobyl/mods/2799?tab=bugs) укажите версии игры, UE4SS и ZoneFPV, сборку дрона, режим полёта, настройки и другие установленные моды. Опишите шаги воспроизведения и приложите соответствующий фрагмент `UE4SS.log`. Для проблем с прорисовкой полезен скриншот с выбранной и фактической дальностью.

**Удаление.** Закройте игру и запустите `Uninstall.ps1` из распакованного установщика, передав путь к папке игры через параметр `-GameRoot`.

<a id="build"></a>
## Сборка из исходников

Используйте [исходники тега v0.3.0-rc4.2](https://github.com/mrwinka/ZoneFPV/tree/v0.3.0-rc4.2). Сведения в `SOURCE_SNAPSHOT.txt` относятся к исходному снимку RC3.

Установите **Visual Studio C++ Build Tools с MSVC x64 и Windows SDK**. В корне репозитория выполните в PowerShell

```powershell
.\Build.ps1
.\Native-Build.ps1
.\Sensory-Build.ps1
```

Скрипты собирают `ZoneFPVInput.exe`, `ZoneFPVNative.dll` и `ZoneFPVSensory.dll` и копируют их в `mod`. Для обоих DLL-скриптов доступен параметр `-NoStage`, который оставляет существующие DLL в папке мода без изменений. Проверьте совместимость `src/sensory_profile.h` с вашей сборкой игры.

### Тепловизор и упаковка

Сборка нативных компонентов не устанавливает UE4SS и не пересобирает ресурсы тепловизора. Используйте согласованные версии Lua, EXE, DLL и контейнеров PAK/UCAS/UTOC. Используйте `Release-Payload.json` из того же архива или той же ревизии исходников. У самостоятельно собранных бинарных файлов они могут отличаться.

### Проверки

Для Lua-тестов требуется **Lua 5.4**, для нативных тестов — **MSVC**. Тест установщика требует полного комплекта файлов, соответствующего манифесту.

```powershell
.\Test.ps1 -LuaPath 'C:\path\to\lua.exe'
.\Test-Native.ps1
.\Test-ThermalRuntime.ps1
.\tests\installer_test.ps1
```

Результаты RC3 в `VALIDATION.md` относятся к той версии. Автоматические проверки не охватывают все игровые сцены, физические контроллеры и длительные полёты.

## Лицензии

Код ZoneFPV распространяется по [лицензии MIT](https://github.com/mrwinka/ZoneFPV/blob/v0.3.0-rc4.2/LICENSE.txt). Шрифт Betaflight OSD распространяется отдельно по GPL-3.0-or-later. Файлы и лицензия шрифта находятся в `mod/fonts`. Для MinHook действует собственная лицензия, включённая в комплект.

