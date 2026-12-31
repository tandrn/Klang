# Первый этап: lyrics и удобства

Обновлено 2026-12-31 перед передачей по [TRANSFER](../TRANSFER.md). Пользователь утвердил
рекомендованный порядок и поручил начать разработку; затем запросил передачу текущей работы.
Удобства реализованы и проверены в симуляторе. Физическая проверка lyrics остаётся открытой.
Следующий крупный этап в этой сессии не начинать.

## Рабочая версия и сохранность

- Ветка main; HEAD fcb574f45ec5c7880e3429ce10b78ae700f0dae7; индекс пуст. Commit/push нет.
- До реализации все 52 файла исходного снимка совпали;
  [исходный снимок](../evidence/stage-one/baseline-working-tree.json) сохранён отдельно.
  При передаче исходные файлы не потеряны; текущий состав — 65 рабочих файлов вне .agent/.
- [Финальная ревизия](../evidence/stage-one/source-revision.json): 24 исходника/тестовых файла,
  все SHA-256 повторно совпали при передаче. Ещё изменены README, ROADMAP и IDEAS-REVIEW.
  [Текущий снимок](../evidence/current-working-tree.json) содержит и прежнюю dirty-работу.
- [Патч этапа](../evidence/stage-one/implementation.patch) сохраняет дельту к копиям до задачи.
  Временные исходные копии: /var/folders/rt/fmrff5vx2qb6cp4xs13q2xz40000gn/T/klang-stage1-baseline-ckarchcy.
  Снимки/патч не являются полной резервной копией проекта или медиатеки.
- Пользовательские медиа не переносились и не удалялись. Проверки использовали отдельные
  тихие simulator fixtures. Не reset/clean/uninstall; продолжать в этой рабочей папке.

## Реализованное поведение

- Очередь → плейлист: текущая песня + фактически отображаемое «Далее», включая ручной
  порядок, вставки, shuffle и переход через конец при repeat-all. ID фиксируются до ввода
  имени; пробелы в имени обрезаются, отсутствующие ID и повторы исключаются с сохранением
  порядка. Playback, позиция, очередь, shuffle и loop не меняются. Отдельный editor case
  `.queue([String])`; после сохранения возвращается очередь. Вход есть в Classic и Modern.
- Закрепления: альбом (AlbumID), исполнитель (каноническое имя), плейлист (UUID).
  Порядок добавления общий для обоих интерфейсов; повторное закрепление добавляет в конец.
  Имя разрешается из живой библиотеки; rename плейлиста сохраняет связь, delete удаляет её.
  Отсутствующие альбомы/исполнители скрываются без потери сохранённой идентичности;
  пустые плейлисты доступны. Classic имеет panels `.pins`/`.collection`, Modern — раздел.
- Сдвиг lyrics: отдельный ID песни, ±30 секунд, шаг 0,1 секунды; плюс задерживает текст.
  Время текста = elapsed − offset; seek по строке = line time + offset. Та же поправка
  применяется к словам. Есть живой просмотр/сброс; удаление песни удаляет её offset.
  LRC/TTML не переписываются. Необязательные поля настроек сохраняют старое декодирование.
- `updateSettings`: copy → atomic write → publish; ошибка записи сохраняет прежнее
  наблюдаемое состояние. Timing sheet принадлежит стабильному PrototypeScreen через
  `model.lyricsTimingSong`, переживает поворот и закрывается при смене песни.
  Последняя production-правка — `.presentationDetents([.large])`: medium обрезал низ sheet.
- Прежние reflow/lazy-cache исправления lyrics сохранены. UI assertions дополнены
  проверкой отсутствия пересечений видимых строк; исходные проверки не ослаблены.

Новые файлы: LibraryPin, LibraryPreferences, LibraryPinButton, PinnedCollectionsSection,
LyricsTiming, LyricsOptionsMenu, LyricsTimingEditor и LibraryConvenienceTests (8 тестов).
Полные пути и изменённые существующие файлы — в финальной ревизии.

## Подтверждённые проверки

Xcode 27.3/27C47, deployment iOS 26, Swift 6; iPhone 17 Simulator, iOS 27.3.
Команды, cwd и фактические exit codes последних запусков: [commands](../evidence/stage-one/commands.json).
Передача перечитала существующие первичные результаты; новых прогонов не запускала.

- Debug build-for-testing: exit 0 по сохранённому отчёту; временный
  /tmp/klang-stage1-build-final.log. Последующие package/UI результаты прочитаны напрямую.
- Финальные пакетные тесты: **69/69, 0 skipped, exit 0**;
  [primary summary](../evidence/stage-one/package-verified-summary.json),
  /tmp/klang-stage1-package-verified.xcresult. Предыдущий package-final тоже был 69/69.
- Финальный UI subset: **4/4, 0 skipped** — ClassicConveniences, ModernConveniences,
  LyricsTimingTrackChange, Queue. [Summary](../evidence/stage-one/ui-verified-summary.json),
  [точные тесты](../evidence/stage-one/ui-verified-tests.json), /tmp/klang-stage1-ui-verified.xcresult.
- Ранее полный выбранный UI batch: **11/13**, два падения;
  [summary](../evidence/stage-one/ui-batch-summary.json), [тесты](../evidence/stage-one/ui-batch-tests.json).
  Прошли обе длинные rotation (180 строк), короткая Modern rotation, landscape transport,
  lyrics return/track change, albums/artists, Modern catalog и resume. Два упавших сценария
  исправлены и входят в финальные 4/4. Единого зелёного прогона всех 13 нет; остальные
  сценарии не повторялись после последних правок высоты sheet/фикстур/ввода тестов.
- Generic iOS **Release: exit 0**, signing disabled;
  [проверка артефакта и происхождение exit](../evidence/stage-one/release-verification.json),
  [сохранённый лог](../evidence/stage-one/release.log). Это подтверждает текущую сборку;
  прежний неподтверждённый exit старого lyrics Release остаётся историческим ограничением.
- Два последовательных read-only ревью не нашли воспроизводимых production-дефектов.
  [Scope и ограничения](../evidence/stage-one/review.json); последние мелкие правки после
  замороженного ревью перечислены отдельно. Ревьюеры не запускали тесты и не управляли UI.

## Причины неудачных попыток и визуальные ограничения

- Два новых package-теста использовали короткие ID; remove требует 64 hex. Исправлены
  фикстуры. Modern UI требовал прокрутки к новому плейлисту в конце lazy list.
- Одинаковые короткие silent-файлы дедуплицировались в одну песню. Добавлен simulator-only
  `-ShortFirstTrack`: 16 секунд у первой, различная длительность остальных. Тест смены
  песни проверяет несколько песен и ждёт доступности lyrics после раскрытия плеера.
- Queue drag: deliberate press 0,65 с, slow drag, hold 0,4 с; обе проверки порядка сохранены.
  Queue прошёл дважды после исправления ввода, включая финальный subset.
- [15 кадров](../evidence/stage-one/screens.json) и [визуальный отчёт](../evidence/stage-one/visual-review.json)
  сохранены с двумя clips/sample sheets: Classic и Modern collapse/expand. В просмотренной
  выборке наложений не было, финальный timing sheet помещается. Classic всё ещё заметно
  меняет перенос строк при сужении. Выборка с повторяющимися кадрами не доказывает FPS
  или идеальную непрерывность движения; физического iPhone в device_list нет.

## Следующий шаг и ресурсы

Новый ведущий читает STATE/эту запись и сверяет снимок. Затем подтверждает пользователю
открытую физическую проверку lyrics; при появлении iPhone проверяет rotation/collapse,
ручное чтение/follow, звук/haptics и частоту кадров. Общая аудиооснова и подробный журнал
истории — следующий согласованный крупный этап, реализации ещё нет. Wi-Fi и остальные
этапы также не начаты. Отдельную AX-работу не возобновлять автоматически.

Все три помощника завершены. Своих проектных сборок/тестов/фоновых команд нет; запись
остановлена по отчёту предыдущей части работы. device_list при передаче: local/iPhone 17
2CDDBD75-8EF6-4A3C-933A-8C49C2F1ECA8 загружен и открыт в панели; daemon PID 242 и runner
PID 38150 сохранены. Не останавливать общий сервис. Новому чату нужен свежий device_open
перед UI-действиями; старые handles не переносимы. Полные логи/xcresult/сырая запись
в /tmp временные; нужные сводки, кадры, clips и manifest сохранены в evidence/stage-one.
Счётчик провайдера и остаток лимита 100 model turns неизвестны.
