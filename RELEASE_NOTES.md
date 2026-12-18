# ZoneFPV 0.3.0 RC 4.2

[ZoneFPV-0.3.0-RC4.2.zip](https://github.com/mrwinka/ZoneFPV/releases/tag/v0.3.0-rc4.2) · [Setup / Установка](SITE_INSTALL.md)

UE4SS is not included. Install a compatible build separately and enable the EngineTick hook.

UE4SS не входит в комплект. Установите совместимую сборку отдельно и включите хук EngineTick.

## What’s new in 0.3.0 RC 4.2

- **Returning from FPV.** Improved ground checks reduce the risk of your character falling through the terrain when you leave FPV.
- **Draw distance.** Improved how the mod handles changes during flight. The effective distance can still fall short of your setting when memory is limited.
- **Mouse wheel support.** Scroll through long lists and settings panels in the PDA and F6 menus.
- **Drone destruction.** Fixed an issue where a drone in Kamikaze or Combined mode could disappear without an explosion when its health reached zero, including from radiation damage.
- **OSD editor.** All 12 color names and the RSSI label are now localized in all five interface languages.

### Highlights from RC 4 and RC 4.1

Camera movement is smoother between physics updates. Earlier updates improved armor rendering, transitions into and out of FPV, and distant terrain near Cordon and the Chornobyl Nuclear Power Plant. You can start flying while thermal vision initializes. The PDA and F6 menus have separate settings for radiation effects with Geiger counter audio and radiation damage to the drone.

## Что нового в 0.3.0 RC 4.2

- **Возврат из FPV.** Улучшена проверка поверхности под персонажем при выходе из режима дрона. Это снижает риск провалиться под землю.
- **Дальность прорисовки.** Улучшена обработка изменений дальности во время полёта. Если памяти недостаточно, фактическая дальность по-прежнему может быть ниже выбранной.
- **Прокрутка колёсиком.** В КПК и меню F6 теперь можно прокручивать длинные списки и панели с настройками.
- **Уничтожение дрона.** Исправлен случай, когда в режиме камикадзе или комбинированном режиме дрон исчезал без взрыва при потере последней единицы прочности, например от радиации.
- **Редактор OSD.** Названия всех 12 цветов и пояснение к RSSI переведены на все пять языков интерфейса.

### Из предыдущих обновлений RC 4 и RC 4.1

Камера движется плавнее между шагами симуляции. Улучшены отображение брони персонажа, переходы в режим FPV и обратно, а также прорисовка дальнего ландшафта у Кордона и ЧАЭС. Полёт можно начать, пока инициализируется тепловизор. В КПК и F6 эффекты радиации со звуком счётчика Гейгера и урон дрону от радиации настраиваются отдельно.

The PDA and F6 menus offer Night Vision and 10 thermal palettes. NIR, SWIR and IR LED are internal identifiers. Saved selections for these three map to Night Vision in RC 4.2.

В КПК и F6 доступны ночное видение и 10 палитр тепловизора. NIR, SWIR и IR LED остались в коде как внутренние идентификаторы. В RC 4.2 этим значениям в старых настройках соответствует ночное видение.

SHA-256 · `93097daf359c196bbacd42ef5e11cfa0b23839e8c13e17936d5e22c90dfb6045`

## Previous releases / Предыдущие версии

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
- Build physics and battery behaviour are approximations. Alternative FPV has reduced remote simulation.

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
- Физика сборки и батарея — приближённые модели. У альтернативного FPV ограничена удалённая симуляция.

## Установка / обновление

1. Установщик рассчитан на **Windows-версию игры Win64**. **Разметка WinGDK / Microsoft Store этим установщиком не поддерживается.**
2. Отдельно установите UE4SS для вашей версии игры. RC3 требует API **EGameThreadMethod.EngineTick** и включённого **хука EngineTick**.
3. Закройте игру, полностью распакуйте **ZoneFPV-0.3.0-RC3.zip** и запустите **Setup.cmd**. Lua, EXE, DLL и PAK/UCAS/UTOC нужно обновлять одним комплектом, затем перезапустить игру. Установщик проверяет манифест, сохраняет настройки/калибровку/раскладки и создаёт резервную копию.
4. Подключите пульт в USB-режиме **Joystick** или геймпад. Загрузите сохранение, откройте КПК → ZoneFPV либо F6, выберите устройство, проверьте направления и калибровку.

По умолчанию: **F6 — настройки · F8 — вход/выход из FPV · F9 — возврат к старту**. Кнопки переназначаются. Для полёта закройте меню/КПК. На GitHub скачивайте приложенный установочный ZIP, а не автоматический архив Source code. UE4SS отдельно; установка через Vortex не проверена.

[Исходники и документация](https://github.com/mrwinka/ZoneFPV) · [Установка и решение проблем](https://github.com/mrwinka/ZoneFPV/blob/main/SITE_INSTALL.md) · [Nexus Mods](https://www.nexusmods.com/stalker2heartofchornobyl/mods/2799)

---

# Archived release notes — superseded downloads

RC3 is the current primary download. The following RC2 notes are retained as history, not the current installation instructions.

# ZoneFPV 0.3.0 RC2

RC2 adds optional battery simulation and includes the scanner, PDA, camera and combat fixes developed after the published RC1.

## Added since RC1

- **LiPo battery simulation:** enable it in **Flight → Main** in the PDA or F6 menu; select **300–20000 mAh** and **2–8S**. Default: 1500 mAh, 6S.
- Consumption follows thrust and manoeuvres. Pack mass, a nonlinear discharge curve, internal resistance, voltage sag/recovery and heating/cooling affect available thrust. This approximates a five-inch quad rather than a specific motor/propeller/battery combination.
- **Movable battery OSD indicator:** remaining charge, voltage, current, used mAh and LOW/LAND warnings. Existing OSD positions are retained.
- A new flight receives a full battery; returning to launch preserves charge. Menus and focus pauses do not drain it. Depletion cuts motor thrust, followed by a short fall and return to the player. Battery simulation can be disabled.

## Corrected since RC1

- **NPC discovery:** recover existing NPCs reactivated from the game's pool without a new creation notification; retain bounded retries for loading models without duplicate pending entries.
- **Scanner tracking:** render brackets in the game UI using the current game frame, removing the independent desktop-overlay delay during camera turns. Small skeletal-pose jitter is filtered without smoothing camera or actor movement.
- **Scanner appearance:** compact DPI-aware brackets and corrected colours; restore native faction icons with distance labels in the game-rendered scanner.
- **Thermal coverage:** handle modular NPC components, including separate head parts, with identity/ownership checks when applying and restoring materials. The scanner does not change NPC visibility or AI.
- **PDA compatibility:** restore the ZoneFPV tab for the runtime's supported class-path formats; keep it out of technician upgrade screens and reject replaced/stale native panels.
- **Field-instrument styling:** native PDA backing, subdued amber selection, cream labels and native fonts; keep the existing menu organisation and functions.
- **Player mouse capture:** stop restoring stale cursor state after FPV, PDA use and Alt+Tab, which could restrict mouse turning to the screen edges.
- **Kamikaze feedback:** prevent the drone's own blast from starting player concussion/dirt sources; retain protection when immediately reentering FPV. NPC damage, impulse, sound and blast visuals remain; ordinary game grenades are unchanged.
- **Aggression reset:** account for confirmed attacks on the drone even when an NPC has no current focused enemy between bursts. Hostility/targets present before flight are preserved.
- **Performance work:** avoid recurring global controller searches, reuse resource-check file handles, remove blocking retries for unavailable effects and reuse collision clearance within the same frame. Precise obstacle checks remain. These changes do not establish a universal FPS gain or eliminate every crash.

## Retained from RC1

Kamikaze, grenade-drop and combined combat modes; selectable vision/thermal palettes; lower camera and flashlight; artifact collection; world scanning; keyboard/mouse/controller/CH capture with Toggle/Hold; controller calibration; **the F6 settings menu duplicated inside PDA → ZoneFPV**. These are existing RC1 features, not new RC2 additions.

## Install / update

1. Install UE4SS compatible with your exact S.T.A.L.K.E.R. 2 PC version separately.
2. Close the game. Extract the complete **ZoneFPV-0.3.0-RC2.zip** archive and run **Setup.cmd**. Update Lua, EXE, DLL and PAK together, then restart the game.
3. Open **PDA → ZoneFPV** or **F6**. Select/calibrate your USB Joystick transmitter or gamepad in **Settings → Controller**.
4. Defaults: **F6 settings, F8 enter/leave FPV, F9 return to launch**. Lower throttle in Acro/Angle or centre it in 3D before entering FPV. Close the menu/PDA to fly.

Updates preserve preferences, calibration and the OSD layout and back up the previous mod. Download the attached installer ZIP; GitHub's automatic Source code archive is for development. No compiler or Python is required by players. UE4SS and other mods are not replaced. Vortex installation is untested.

RC2 remains a release candidate. Automated tests cannot validate every game scene, NPC appearance or other-mod combination. Loading distance can increase RAM/streaming cost and cannot create missing collision; Alternative FPV retains reduced remote simulation. Battery behaviour is approximate. Older releases, including the author-tested stable 0.2.0, remain available.

[Full feature list and source](https://github.com/mrwinka/ZoneFPV) · [Installation / troubleshooting](https://github.com/mrwinka/ZoneFPV/blob/main/SITE_INSTALL.md) · [Nexus Mods](https://www.nexusmods.com/stalker2heartofchornobyl/mods/2799)

## Русский

**Новое в RC2:** отключаемая эмуляция LiPo 300–20000 mAh, 2–8S с расходом от нагрузки, влиянием массы/напряжения на тягу, просадкой и восстановлением напряжения; показатель батареи в OSD и предупреждения LOW/LAND. Меню — **«Полёт → Основное»**. Новый полёт заряжает батарею, F9 сохраняет остаток.

**Исправления после опубликованной RC1:** повторное обнаружение активированных NPC; отрисовка рамок в текущем кадре игры и компактный вид сканера со значками фракций; покрытие модульных NPC тепловизором; появление вкладки ZoneFPV в обычном КПК и защита экрана техника; оформление «Полевой прибор»; захват мыши после FPV/КПК/Alt+Tab; налёт и контузия от собственного камикадзе, в том числе при немедленном повторном входе; сброс только вызванной дроном агрессии; сокращение лишних поисков, операций с файлами и повторных проверок столкновений.

**Сохранены возможности RC1:** вооружение, видение, сбор артефактов, нижняя камера, фонарик, свободные назначения кнопок/CH и **дублирование меню F6 в КПК**. При обновлении закрыть игру, распаковать весь архив и запустить **Setup.cmd**; настройки и калибровка сохраняются. Модель батареи приблизительная, гарантированный прирост FPS и устранение всех вылетов не заявляются.
