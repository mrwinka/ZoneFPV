## RC4 highlights

- Smoother camera motion between physics steps. Removed a repeated search for unused radiation materials that caused periodic stutters.
- Improved distant terrain around the Cordon and the Chornobyl plant. Detailed geometry depends on streaming capacity.
- F6 and the PDA now have separate durability settings for radiation effects with Geiger audio and radiation damage to the drone. Both default to off. Damage requires drone durability.
- Flight starts while thermal vision initializes. Switching palettes reuses the camera material. Rain effects recover after weather changes.

Short pauses can still occur when entering or leaving FPV.

Download ZoneFPV-0.3.0-RC4-smooth-flight.zip, close the game, extract the full archive and run Setup.cmd. Requires compatible UE4SS with EngineTick enabled. F6 opens settings, F8 toggles FPV and F9 resets the drone.

## Новое в RC4

- Камера плавнее движется между шагами физики. Убран повторный поиск материалов радиации, вызывавший рывки.
- Исправлены пропуски дальнего рельефа у Кордона и ЧАЭС. Детализация зависит от доступных ресурсов.
- В разделе **F6 → Прочность** и в КПК отдельно включаются эффекты радиации с треском счётчика и урон дрону от радиации. По умолчанию оба параметра выключены. Для урона нужна включённая прочность.
- Полёт начинается во время подготовки тепловизора. При смене палитры используется уже созданный материал камеры. После смены погоды восстанавливаются эффекты дождя.

При входе в FPV и выходе возможна короткая пауза.

Закройте игру, распакуйте весь ZIP и запустите Setup.cmd. Нужен совместимый UE4SS с включённым EngineTick.

SHA-256 fbf08fb968c4db41dd05fb98636f16f576114db76aff754ab24b1b6302b955eb
