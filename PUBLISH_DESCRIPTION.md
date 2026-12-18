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

[Known issues](README.md#en-support) · [Ограничения](README.md#support)
