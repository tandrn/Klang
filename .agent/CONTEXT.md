# Долговременный контекст

Обновлено: 2027-01-01. Краткий индекс; действующие инструкции — в [AGENTS.md](../AGENTS.md).
Новые просьбы пользователя и фактический код могут уточнять эту запись.

## Требования и дизайн

- Klang — офлайн-плеер iPhone; Classic и Modern равноправны, состояние общее. Поведение
  функций и пользовательских жестов: [README](../README.md#classic-и-modern).
- Пользователь предпочитает русский язык и автономную работу в согласованном объёме.
  При длительных этапах сообщать прогресс примерно раз в минуту. Беречь диск Mac:
  ограничивать build outputs, сохранять компактные evidence и удалять свои временные сборки.
- 2026-12-31 пользователь остановил отдельную работу по спецвозможностям; автоматически
  её не возобновлять. Затем утвердил [порядок](../ROADMAP.md) и поручил начать: lyrics/удобства
  → общая аудиооснова Gapless/Crossfade/EQ и подробная история → Wi-Fi →
  Replay/смарт-подборки/waveform/виджеты → отдельные винил/CarPlay.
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
  Production пока прежний; далее fixed pass frame domain/duration и seek/restore mapping,
  command fence, реальная доставка истории. MP3/realtime/physical acceptance открыты.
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

Последние два решения приняты по запросу пользователя 2026-12-31; основания — [SOURCES.md](SOURCES.md).
Для будущего существенного решения сохранять дату, статус, причину и ссылку на реализацию
или запись задачи. Не превращать гипотезу расследования в архитектурное решение.

Исторические подробности: workspace `../Handoffs/2026-12-31-lyrics-rotation/` относительно
корня репозитория, HANDOFF.md и CODE-MAP.md. Это внешний необязательный архив. Старый
IMPORT-ROADMAP.md содержит предложения и устаревшие описания: статус функции сверять с кодом
и README, а проверенность — со свежими свидетельствами задачи.
