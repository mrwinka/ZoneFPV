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
