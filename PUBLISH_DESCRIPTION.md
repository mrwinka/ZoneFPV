# ZoneFPV 0.3.0 RC3

**RC3 is a prerelease / release candidate, not a stable release.** Fly an FPV drone using a USB transmitter or gamepad. The F6 settings menu is also available inside **PDA → ZoneFPV**, with shared preferences.

## New and expanded in RC3

- **Drone build and physics.** Optional build dynamics use body, battery and camera mass, dimensions and placement to calculate centre of mass and rotational inertia. Motor response, torque limits, propeller size, drag, friction and impact response are configurable. This is an approximation, not a certified replica of a real aircraft.
- **Ready build presets.** Choose **3-inch cinewhoop (350 g, 4S 850 mAh)**, **5-inch freestyle (650 g, 6S 1500 mAh)** or **7-inch long range (920 g, 6S 3000 mAh)**. Edit and import/export a complete custom build; changing presets preserves your custom profile.
- **Rates workbench.** Legacy, Actual and Betaflight rate models; separate roll/pitch/yaw curves, expo and limits, with a graph. Import/export ZoneFPV rates or import one supported Betaflight CLI rate profile without replacing the rest of the build.
- **OSD Studio.** Searchable, grouped library of **15 indicators**, a central preview and a property inspector. Select, move and resize elements; adjust visibility, colour, font and crosshairs. Four layout slots, including free flight, reconnaissance and minimal presets, plus layout import/export.
- **Wind and separate links.** Configure steady/vertical wind and gusts. Optional control and video links have independent range and loss/recovery settings.
- **World loading controls.** World, rendering and far-foliage coverage are managed with memory checks and gradual application. The selected distance and actually applied coverage can differ; see the limitations below.
- **PDA and thermal runtime revisions.** PDA construction and vision work are staged on the supported UE4SS EngineTick path. Thermal processing and restoration include ownership checks and bounded work between frames.

## Included equipment and flight tools

- **Combat:** unarmed, kamikaze, grenade-drop or combined grenade-drop + kamikaze drones. Configure impact-speed threshold and explosion power; choose activated RGD-5/F-1 grenades and 1–20 or unlimited charges. Remaining ammunition is shown in flight.
- **Vision and cameras:** selectable night/infrared-style and thermal palettes, independent analog-camera effects, body-mounted lower camera and a button-operated flashlight.
- **Artifacts and scanning:** collect nearby artifacts with a configurable 0.5–10 m reach. Display loaded NPCs, mutants and anomalies with scanner brackets, distances and NPC faction icons.
- **Controls and battery:** Acro, Angle and reversible-thrust 3D; controller calibration and keyboard/mouse/controller/CH capture with Toggle/Hold. Optional LiPo simulation models consumption, voltage sag, temperature and pack mass, with battery telemetry.

## Latest correction

When a native thermal **restoration** operation reaches its time limit, its response now allows the existing bounded restore retry instead of ending that retry path. Identity and ownership checks remain required. This corrects the retry contract; it does **not** establish that every repeated-flight thermal problem is fixed.

## Known limitations

- **White distant terrain/areas have not been confirmed fixed.**
- Adaptive loading **reduces applied distance under memory pressure**, while retaining the requested choice. It cannot guarantee missing geometry, foliage or collision; increased range also costs memory.
- **Long live soak testing and thermal vision after repeated FPV flights are not confirmed fixed or fully validated.** Do not read the RC3 label as a universal crash, FPS or compatibility guarantee.
- NIR/SWIR, build physics and battery behaviour are approximations. Alternative FPV has reduced remote simulation.

## Install / update

1. This installer targets the **Windows Win64 PC build** of S.T.A.L.K.E.R. 2. **WinGDK / Microsoft Store layouts are not supported by this installer.**
2. Install a UE4SS runtime compatible with your exact game update separately. RC3 requires **EGameThreadMethod.EngineTick** and an enabled **EngineTick hook**.
3. Close the game, extract the complete **ZoneFPV-0.3.0-RC3.zip** and run **Setup.cmd**. Update the matching Lua, EXE, DLL and PAK/UCAS/UTOC files together, then restart the game. The installer checks the release manifest, preserves settings/calibration/layouts and backs up the previous mod.
4. Connect a transmitter in **USB Joystick** mode or a gamepad. Load a save, open PDA → ZoneFPV or F6, select/calibrate the device and check stick directions.

Defaults: **F6 settings · F8 enter/leave FPV · F9 return to launch**. Buttons can be reassigned. Close the menu/PDA to fly. Download the attached installer ZIP rather than GitHub's automatic Source code archive. UE4SS is not bundled. Vortex installation is untested.

[Source and documentation](https://github.com/mrwinka/ZoneFPV) · [Installation / troubleshooting](https://github.com/mrwinka/ZoneFPV/blob/main/SITE_INSTALL.md) · [Nexus Mods](https://www.nexusmods.com/stalker2heartofchornobyl/mods/2799)

## Русский
# ZoneFPV 0.3.0 RC3

**RC3 — предварительный выпуск / кандидат в релиз, не стабильная версия.** Управляйте FPV-дроном с USB-пульта или геймпада. Меню настроек F6 также продублировано внутри **КПК → ZoneFPV**; параметры у обоих меню общие.

## Что добавлено и расширено в RC3

- **Сборка и физика дрона.** Отключаемая динамика сборки учитывает массу, размеры и положение корпуса, батареи и камеры при расчёте центра тяжести и инерции вращения. Настраиваются отклик моторов, пределы крутящего момента, размер пропеллеров, сопротивление, трение и реакция на столкновения. Это приближённая модель, не сертифицированная копия реального дрона.
- **Готовые сборки.** **3″ cinewhoop — 350 г, 4S 850 mAh; 5″ freestyle — 650 г, 6S 1500 mAh; 7″ long range — 920 г, 6S 3000 mAh.** Можно редактировать и импортировать/экспортировать полную пользовательскую сборку. Выбор готовой сборки не удаляет ваш профиль.
- **Редактор рейтов.** Модели Legacy, Actual и Betaflight; отдельные кривые, expo и ограничения roll/pitch/yaw с графиком. Импорт/экспорт рейтов ZoneFPV и импорт одного поддерживаемого CLI-профиля Betaflight без замены остальных параметров сборки.
- **OSD Studio.** Библиотека из **15 показателей** с поиском и группами, отдельный предпросмотр и панель свойств. Выбор, перемещение и изменение размера элементов, настройка отображения, цвета, шрифта и прицелов. Четыре слота раскладки, включая «Свободный полёт», «Разведка» и «Минимальный», а также импорт/экспорт макета.
- **Ветер и раздельные каналы связи.** Постоянный и вертикальный ветер, порывы. Для управления и видео можно включить независимые дальности, потерю сигнала и восстановление.
- **Подгрузка мира.** Покрытие мира, прорисовки и дальней растительности применяется постепенно с проверками памяти. Выбранная дальность может отличаться от фактически применённой — ограничения перечислены ниже.
- **Переработка КПК и тепловизора.** Построение КПК и обработка видения выполняются этапами через поддерживаемый UE4SS EngineTick. Тепловизор и восстановление материалов используют проверки владельца и ограниченную работу между кадрами.

## Оснащение и возможности полёта

- **Боевые режимы:** обычный дрон, камикадзе, сброс гранат и совмещённый сброс + камикадзе. Настраиваются минимальная скорость удара и мощность взрыва. Для сброса доступны активированные RGD-5/F-1, 1–20 зарядов или неограниченный боезапас. Остаток отображается в полёте.
- **Видение и камеры:** ночные/инфракрасные режимы и тепловизионные палитры, независимый эффект аналоговой камеры, закреплённая на корпусе нижняя камера и фонарик по кнопке.
- **Артефакты и сканирование:** сбор ближайшего артефакта с дистанцией 0,5–10 м. Рамки и расстояния до загруженных NPC, мутантов и аномалий; значки фракций NPC.
- **Управление и батарея:** Acro, Angle и двунаправленная тяга 3D, калибровка пульта и назначение клавиатуры/мыши/кнопок пульта/CH с режимами «Переключение» и «Пока зажата». Отключаемая эмуляция LiPo учитывает расход, просадку напряжения, температуру и массу батареи; показатели доступны в полёте.

## Последняя правка

При превышении лимита времени нативная операция **восстановления тепловых материалов** теперь возвращает ответ, позволяющий выполнить предусмотренную ограниченную повторную попытку. Проверки личности и владельца объекта сохраняются. Исправлен механизм повтора; это **не подтверждает** устранение всех проблем тепловизора после повторных полётов.

## Известные ограничения

- **Исправление белых дальних участков мира не подтверждено.**
- Адаптивная подгрузка **снижает фактически применённую дальность при нехватке памяти**, сохраняя выбранное значение. Она не гарантирует наличие отсутствующей геометрии, растительности или коллизий; повышенная дальность также расходует память.
- **Длительная игровая проверка и тепловизор после повторных входов в FPV ещё не подтверждены исправленными и полностью проверенными.** RC3 не означает гарантированное отсутствие вылетов, прирост FPS или совместимость со всеми сборками игры.
- NIR/SWIR, физика сборки и батарея — приближённые модели. У альтернативного FPV ограничена удалённая симуляция.

## Установка / обновление

1. Установщик рассчитан на **Windows-версию игры Win64**. **Разметка WinGDK / Microsoft Store этим установщиком не поддерживается.**
2. Отдельно установите UE4SS для вашей версии игры. RC3 требует API **EGameThreadMethod.EngineTick** и включённого **хука EngineTick**.
3. Закройте игру, полностью распакуйте **ZoneFPV-0.3.0-RC3.zip** и запустите **Setup.cmd**. Lua, EXE, DLL и PAK/UCAS/UTOC нужно обновлять одним комплектом, затем перезапустить игру. Установщик проверяет манифест, сохраняет настройки/калибровку/раскладки и создаёт резервную копию.
4. Подключите пульт в USB-режиме **Joystick** или геймпад. Загрузите сохранение, откройте КПК → ZoneFPV либо F6, выберите устройство, проверьте направления и калибровку.

По умолчанию: **F6 — настройки · F8 — вход/выход из FPV · F9 — возврат к старту**. Кнопки переназначаются. Для полёта закройте меню/КПК. На GitHub скачивайте приложенный установочный ZIP, а не автоматический архив Source code. UE4SS отдельно; установка через Vortex не проверена.

[Исходники и документация](https://github.com/mrwinka/ZoneFPV) · [Установка и решение проблем](https://github.com/mrwinka/ZoneFPV/blob/main/SITE_INSTALL.md) · [Nexus Mods](https://www.nexusmods.com/stalker2heartofchornobyl/mods/2799)

## Licensing / Лицензии

ZoneFPV code is MIT (LICENSE.txt). Betaflight OSD font is separately GPL-3.0-or-later with source/license in mod/fonts. MinHook retains its included license. UE4SS and proprietary game binaries/assets are not bundled.

Код ZoneFPV — MIT (LICENSE.txt), шрифт Betaflight — отдельно GPL-3.0-or-later с исходником/лицензией в mod/fonts. Сохранена лицензия MinHook. UE4SS и проприетарные бинарники/ассеты игры не включены.