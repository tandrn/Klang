# Проверки и границы подтверждения

Контрольная точка разработки: 2027-01-01. Числа ниже относятся к сохранённым ревизиям
соответствующих этапов. Они не заменяют проверки нового изменения или другого устройства.

## Свежая проверка публикуемого snapshot

Перед публикацией на текущих исходниках повторно выполнены:

- **Mac package tests: 49/49**, включая 19 history; failures 0, compiler warnings 0.
- **Generic iOS Simulator build: exit 0**, strict concurrency complete, warnings-as-errors,
  code signing отключён. Это сборка без установки и запуска UI-тестов.
- Source hashes до и после запусков совпали; удалены только свои временные outputs
  объёмом около 697 MiB. Первичные логи сохранены локально с удалением машинных путей/ID.

Проверенная среда: Xcode 27.3/27C47, Swift 6.4.4 в language mode 6. Новых заявлений о
физическом iPhone, слышимом стыке или 120 FPS эта проверка не добавляет.

## Сохранённые результаты этапов

| Область | Проверено | Ограничения |
| --- | --- | --- |
| Lyrics и удобства | 69/69 package tests, 4/4 финального UI subset, Release build exit 0 | Один полный зелёный прогон всех прежних 13 UI-сценариев отсутствует; физическая плавность отдельно |
| Transport contract | Mac 30/30; iOS Simulator 85/85; независимое ревью без существенных findings | Модуль ещё не подключён к Playback |
| History core/store | Mac 49/49, включая 19 history; iOS Simulator history 19/19; initial findings исправлены | Fake timeline, без живого production render; fixture 1000 intervals не является длительным soak |
| Same-format PCM | 12/12, max output error 0; отрицательный контроль обнаружен | Offline Mac, одинаковый формат обоих источников, EQ bypass |
| Mixed-format engine probe | 6/6 цепочек, max output error 0; 5/5 observation cases | PCM/ALAC/FLAC/AAC, mono/stereo, 44.1/48/96 kHz; offline Mac |
| C SPSC канал | 20 000 блоков / 1 280 000 кадров под ThreadSanitizer, без diagnostics | Это проверка целостности и порядка, не гарантия realtime deadlines |
| Отрицательный PCM контроль | Sample-only delay 7 frames даёт sample mismatch 0.2719279 | Валидные token/cursor/duration; runner требует конкретную категорию ошибки |
| Совместимость нового probe с iOS | iOS 26 Simulator typecheck exit 0 | Исполнения probe на iOS или физическом устройстве этим не подтверждено |

Normalized PCM oracle и adapter используют PCMStream/AVAudioConverter с разным разбиением.
Отдельный native-rate oracle сравнивает payload и длину с созданным синтетическим оригиналом.
Совпадение output с подготовленным PCM не является независимой оценкой качества SRC/кодека.

Внешняя работа Klang Lab/FPS ведётся отдельно. Частота вызовов UIKit не доказывает число
показанных кадров; подтверждения постоянных 120 FPS эта контрольная точка не содержит.

## Запуск проверок

Из корня репозитория, переносимая логика и SQLite core/store на Mac:

~~~sh
cd Packages/ClickWheelKit
swift test -Xswiftc -warnings-as-errors -Xswiftc -strict-concurrency=complete
~~~

Изолированный mixed-format/codec и output observation probe:

~~~sh
python3 Verification/AudioFoundation/run_engine_probe.py
~~~

Runner создаёт короткие синтетические fixtures, собирает C/Swift проверку, выполняет TSAN,
позитивный и отрицательный прогоны, same-format regression и iOS typecheck. Свои temporary
outputs удаляет после экспорта компактных результатов. Его локальные результаты появляются
в .agent/evidence/engine-adapter. Реальная музыка и аудиоустройство для probe не нужны.

Для package tests на iOS Simulator выбрать доступный destination в Xcode и схему
ClickWheelKit-Package. Для UI-сценариев — схему WheelPrototype и отдельную тестовую медиатеку.
Не удалять основную установленную копию приложения ради проверки.

## Что ещё предстоит

- Постоянная система source frames, точная длительность, seek и restore при смене формата.
- Реальный adapter в приложении: подготовка соседа, команды и отмена на границах треков.
- История из подтверждённого production output, durable cadence и согласованное удаление медиа.
- MP3 decoding, ADTS AAC, WAV/AIFF container matrix и нестандартные channel layouts.
- Фон, interruptions, смена аудиовыходов, задержка и слышимые стыки на физическом iPhone.
- Crossfade, headroom, частотная характеристика EQ и итоговые проверки обоих интерфейсов.

Сырые локальные логи, записи экранов и машинные checkpoint-файлы не публикуются в Git.
После клонирования эту таблицу следует читать как отчёт о прежних проверках; новый результат
получается новым запуском на конкретной ревизии. Рабочие записи доступны в [.agent](../.agent/README.md).
