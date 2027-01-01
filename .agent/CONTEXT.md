# Долговременный контекст

Обновлено: 2027-01-01. Краткий индекс; действующие инструкции — в [AGENTS.md](../AGENTS.md).
Новые просьбы пользователя и фактический код могут уточнять эту запись.

## Текущий экспериментальный аудиопуть

- Актуальный завершённый блок — [Klang Lab integration](tasks/device-output-integration.md);
  прежняя session-transfer запись относится к историческому hosted gate.
- Общие audio sources живут в пакете, Verification использует symlinks. Default ClickWheelUI
  сохраняет прежний Playback; KLANG_DEVICE_AUDIO добавляется только в staged Lab package.
- Пользователь разрешил закончить Lab-проверки и отправить все source changes на GitHub;
  установленный основной Klang и пользовательская медиатека исключены из выполнения.
  Блок проверен и опубликован; следующего product scope нет. Пользователь сигналы не слушал.
  Реальные routes/background/phone interruptions, MP3, crossfade/EQ остаются отдельно.

## Требования и дизайн

- Klang — офлайн-плеер iPhone; Classic и Modern равноправны, состояние общее. Поведение
  функций и пользовательских жестов: [README](../README.md#classic-и-modern).
- Пользователь предпочитает русский язык и автономную работу в согласованном объёме.
  При длительных этапах сообщать прогресс примерно раз в минуту. Беречь диск Mac:
  ограничивать build outputs, сохранять компактные evidence и удалять свои временные сборки.
- 2027-01-01 пользователь [отложил подготовку к Codex for Open Source](tasks/oss-program.md)
  после обсуждения шансов отбора. Не менять лицензию/оформление ради программы
  и не подавать заявку без новой явной просьбы; публичность репозитория не менялась.
- 2026-12-31 пользователь остановил отдельную работу по спецвозможностям; автоматически
  её не возобновлять. Затем утвердил [порядок](../ROADMAP.md) и поручил начать: lyrics/удобства
  → общая аудиооснова Gapless/Crossfade/EQ и подробная история → Wi-Fi →
  Replay/смарт-подборки/waveform/виджеты → отдельные винил/CarPlay.
- 2027-01-01 пользователь сохранил доработанные идеи в [ROADMAP](../ROADMAP.md): пять
  корпусов Classic, вкладыш альбома/справки/открытки, материальность Modern, тактильные
  ориентиры, объявление трека и вечерние режимы. Wi-Fi сначала получает небольшой
  нативный Mac-отправитель; полный Modern для macOS с общим KlangCore — отдельный этап.
  Текущую аудиооснову продолжать в новом чате по [передаче](tasks/session-transfer.md).
- Все 36 идей оценены в [IDEAS-REVIEW](../IDEAS-REVIEW.md), добавлены 8 предложений.
  Очередь в плейлист, закрепления и сдвиг lyrics реализованы в [первом этапе](tasks/stage-one.md);
  приёмка плавности lyrics на физическом iPhone остаётся открытой. Аудиооснова/история:
  начаты [проектирование и offline PCM-spike](tasks/audio-foundation.md); engine/store
  в приложение ещё не включены. Два P2 по authority квалификации и timeline истории
  исправлены в контракте. [Transport gate 2](tasks/transport.md) реализован изолированно:
  Mac 30/30, iOS retry 85/85, независимое ревью без существенных замечаний.
  [History core/store с fake timeline](tasks/history.md) завершён: Mac 49/49, iOS history
  19/19; оба initial P2 закрыты, final review без новых существенных P1/P2. System SQLite3
  хранит атомарные Qualification/checkpoint/legacy import; production adapter ещё не подключён.
  [Offline engine probe](tasks/engine-adapter.md) завершён: mixed PCM/ALAC/FLAC/AAC,
  ограниченные PCM/observation buffers, actual offline output и fault checks; final review
  без новых P1/P2. Output success сам по себе не доказывает успешный source render.
  [Fixed pass frames/duration и seek/restore](tasks/frame-mapping.md) проверены offline:
  21cases/504renders, PCMerror0, independent review без P1/P2. Preflight и replay от начала
  фиксируют canonical координаты; быстрый seek/реальные routes ещё не проверены.
  [Commands/cancellation fence](tasks/command-fence.md) проверен offline с настоящим
  reducer:189cases/9policy groups/PCMerror0; initial P2 repeated Resume воспроизведён,
  исправлен и закрыт fresh review без новых P1/P2. C bounded commands/ACK/PCM используют
  effective fence и generation; callback-entry admission/late/full явно описаны.
  [Confirmed spans → Recorder/SQLite](tasks/history-delivery.md) завершён offline:
  cadence5s/commit receipts/restore,20cases; Mac52(history22), iOS history22; два initial
  P2 воспроизведены/исправлены и закрыты fresh review.
  [Staged media deletion](tasks/media-deletion.md) реализован opt-in: schema2 durable
  intent→fence/drain/release→staging→history/settings purge→unlink, bounded leases/queue.
  Mac57/iOS27, deletion8+28fault scenarios; final review закрыл converter-input P2.
  Gate завершён offline: после final fix заново прошли history20/frame21+504/
  command189+TSAN/engine6+5+TSAN+same-format12, source hashes совпали.
  [Контракт](../Verification/AudioFoundation/MEDIA-DELETION.md). Production остаётся на прежнем Playback.
  MP3/physical acceptance открыты. Пользователь разрешил следующий изолированный
  [hosted realtime adapter](tasks/realtime-adapter.md) завершён:10groups/6codecs/error0,
  C/ObjC/Swift TSAN, оба negatives/typecheck; partial-cleanup P2 закрыт fresh final review.
  Пользователь поручил [изолированную PlayQueue/reducer интеграцию](tasks/queue-transport.md):
  actual queue/overload + transactional whole receipts,20groups/6fixtures/error0,
  sleep P2 закрыт fresh final review;
  production queue/UI/history и hardware остаются отдельными gates.
  Затем пользователь поручил [изолированный decoder/refill coordinator](tasks/decoder-refill.md)
  с полным исполнением настоящих iOS-моделей:27/27iOS TSAN,6fixtures/error0,
  оба review P2 закрыты fresh final review. Production не переключён.
  [Общий hosted history/SQLite/media lifecycle](tasks/audio-lifecycle.md) завершён:
  единый confirmed receipt → bounded staging → durable terminal receipt → staged deletion;
  leased decoder/restore,70/70iOS TSAN, оба P2 закрыты fresh review. Production прежний.
- Ахроматическая палитра, обе темы; оранжевый акцент отклонён. Декоративную рамку дисплея
  и её переключатель удалили по просьбе пользователя. Опциональный фон из обложки допустим.
- Цель пользователя — максимально плавные анимации всего приложения и 120 fps на подходящем
  устройстве. Достижение пока не измерено; поведение и способы проверки: [MOTION.md](../MOTION.md).
- Доступность, сохранность медиа и базовый офлайн-режим: обязательные правила AGENTS.md.
  Текст песни должен сохранять место ручного чтения при повороте; реальные word timings
  нужны для подсветки по словам. Остальные требования: [текст](../README.md#текст-песни).

## Архитектура: куда смотреть

| Область | Источник истины |
| --- | --- |
| Обзор разделения библиотеки, аудио и UI | [README: устройство проекта](../README.md#устройство-проекта) |
| Вход, общий экран и адаптивная компоновка | [WheelPrototypeApp](../App/WheelPrototypeApp.swift), [PrototypeScreen](../Packages/ClickWheelKit/Sources/ClickWheelUI/PrototypeScreen.swift) |
| Общая модель обоих интерфейсов | [PrototypeModel](../Packages/ClickWheelKit/Sources/ClickWheelUI/PrototypeModel.swift) |
| Файлы/импорт и последовательное аудио | [MusicLibrary](../Packages/ClickWheelKit/Sources/ClickWheelUI/MusicLibrary.swift), [AudioSessionController](../Packages/ClickWheelKit/Sources/ClickWheelUI/AudioSessionController.swift), [Playback](../Packages/ClickWheelKit/Sources/ClickWheelUI/Playback.swift) |
| Контракт движка и подробной истории | [AUDIO-FOUNDATION](../AUDIO-FOUNDATION.md), [текущий этап](tasks/audio-foundation.md); AVAudioEngine пока кандидат, SQLite core/store реализован изолированно: [History](tasks/history.md) |
| Жесты колеса и переносимая логика | [ClickWheelCore](../Packages/ClickWheelKit/Sources/ClickWheelCore) |
| Платформы/сборка/тесты | [Package.swift](../Packages/ClickWheelKit/Package.swift), [README: тестирование](../README.md#тестирование), [Xcode-проект](../WheelPrototype.xcodeproj/project.pbxproj) |

## Принятые решения и причины

| Решение | Причина / основание |
| --- | --- |
| Сохранять одну модель/медиатеку/очередь для Classic и Modern | Переключение интерфейса сохраняет прослушивание; существующая архитектура PrototypeModel |
| Сохранить имена WheelPrototype/ClickWheelKit и bundle ID | Косметическое переименование не оправдывает риск для подписи и доступа к данным |
| Не возвращать присваивание `UIUpdateLink.requiresContinuousUpdates = false` | Подтверждённый UIKit assertion; защита и объяснение в [DisplayRefresh.swift](../Packages/ClickWheelKit/Sources/ClickWheelUI/DisplayRefresh.swift) |
| Не форсировать непрерывный idle refresh ради 120 fps | Цель — плавность активных переходов; частоту и энергопотребление проверять на телефоне |
| Память в обычных файлах; один ведущий пишет STATE | Переносимость между подпиской/API, малый входной контекст, отсутствие конфликтов и новых сервисов |
| Планировать законченные этапы с запасом на проверку | Лимит пользователя 100 model turns; счётчик не всегда доступен, размер команды не добавляет квоту |
| Фиксировать rate и actual EOF frameCount на проход; restore хранит целый кадр | 2027-01-01, offline reference принят: нет дрейфа при SRC/route planning; eager preflight/replay требуют будущей оптимизации. [Этап](tasks/frame-mapping.md) |
| Принимать boundary и command ACK в render-порядке до UI | 2027-01-01, offline command gate: before/at отменяет incoming, after действует на новый current; publication требует confirmed ACK. [Контракт](../Verification/AudioFoundation/COMMAND-FENCE.md) |
| Staged deletion — один lifecycle owner/root, все reads/imports через admission | 2027-01-01, opt-in реализация: durable intent до revoke/fence; rename/unlink после release readers. Production integration ещё не проверена. [Задача](tasks/media-deletion.md) |
| Semantic queue changes принимаются после matching whole-output ACK в render-порядке | 2027-01-01, isolated hosted owner: полная PlayQueue copy, Busy1intent, edits/seek paused до refill/Resume; held-host deadline reservation. [Контракт](../Verification/AudioFoundation/QUEUE-TRANSPORT.md) |

Последние два решения приняты по запросу пользователя 2026-12-31; основания — [SOURCES.md](SOURCES.md).
Для будущего существенного решения сохранять дату, статус, причину и ссылку на реализацию
или запись задачи. Не превращать гипотезу расследования в архитектурное решение.

Исторические подробности: workspace `../Handoffs/2026-12-31-lyrics-rotation/` относительно
корня репозитория, HANDOFF.md и CODE-MAP.md. Это внешний необязательный архив. Старый
IMPORT-ROADMAP.md содержит предложения и устаревшие описания: статус функции сверять с кодом
и README, а проверенность — со свежими свидетельствами задачи.
