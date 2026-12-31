# History core/store — fake timeline gate 3

Обновлено: 2027-01-01, Europe/Moscow. Пользователь поручил следующий history gate и
экономное использование диска. **Fake timeline core/store завершён**; итоговое ревью
закрыло оба P2, новых существенных P1/P2 нет. Подготовлена передача следующему чату.

## Вход и scope

main, HEAD fcb574f45ec5c7880e3429ce10b78ae700f0dae7, индекс пуст. Все71 входных SHA-256
совпали: [входной снимок](../evidence/history/input-working-tree.json). Добавлены только
History.swift, HistoryDatabase.swift, HistoryStore.swift, HistoryRecorder.swift и
HistoryStoreTests.swift в Sources/ClickWheelUI и Tests/ClickWheelUITests пакета.
Прежние файлы не менялись, production Playback/store ещё не соединены.

## Реализовано и границы

- Sendable/Codable render inputs: pass metadata/normal или legacyAlreadyCounted, source
  ranges, session/timeline/UTC anchors, interval/event IDs, sequence, gaps и batch IDs.
- SQLite actor, system SQLite3/CryptoKit без внешних пакетов. Explicit create/openExisting,
  version/library checks без пересоздания missing/corrupt/future store. FULL sync, default
  DELETE journal. Baseline/marker/coverageStart импортируются атомарно и однократно.
- Checkpoint одной транзакцией включает интервалы/events/pass/ranges/Qualification и
  revision. Qualification once/passID, точное пересечение75% новых source frames;
  после зачёта минуты продолжаются. Counter derived legacy baseline + qualifications.
- Batch retry idempotent по ID + SHA256 fingerprint, immutable row retry сверяет payload.
  Delete transaction удаляет baseline/pass/events/intervals/qualification с tombstone,
  запрещающей позднему checkpoint воскресить трек. Координация с удалением медиа — adapter.
- Summary читает256строк за раз; union только внутри session/timeline, с UTC clipping
  периода и timezone, который задаёт Calendar caller. Clock jumps отмечены anchor ambiguity.
- Recorder — bounded queue для retry, notice при I/O, explicit gap при overflow;
  без legacy fallback. Только control-side, realtime channel и5s render cadence — adapter.

## Завершённые проверки

Первый Mac run после core: все тесты прошли. Добавлены проверки изменённого batch payload,
неверного interval mapping и terminal events. После исправлений Mac **49/49**, включая
history **19/19**, exit 0, compiler warnings 0; primary:
[команда/exit](../evidence/history/macos.json), stdout/stderr рядом. Это XCTest fake timeline
с временными SQLite fixtures, не пользовательская библиотека. Есть реальный SQLITE_FULL
через max_page_count, before/after commit faults, migration, restore, overlap, midnight,
UTC jump, buffer overflow, delete/corruption/future schema и1000intervals(<2MB).
Initial Mac **47/47**, history17, compiler warnings0; iOS history **17/17**, exit0.
Reviewer history_store_review нашёл два P2: mixed interval/event checkpoint откатывает
lastFrame; pass-less checkpoint может застрять после delete.
[Findings](../evidence/history/initial-review-findings.json). Исправления/новые регрессии
внесены: one-timeline checkpoint, pass snapshots до buffer, chronological records и
durable cursor/closed epoch. Финальный reviewer history_store_final_review сверил
[точную ревизию](../evidence/history/source-revision.json), patch и первичные результаты:
оба P2 закрыты, новых существенных P1/P2 нет. [Итоговое ревью](../evidence/history/review.json).
Reviewer выполнял только чтение и сверку хешей, собственных tests/builds не запускал.
Финальный iOS Simulator history **19/19**, failed/skipped 0, runtimeWarnings пуст, exit 0:
[команда/exit](../evidence/history/ios.json), [xcresult summary](../evidence/history/ios-summary.json),
[test tree](../evidence/history/ios-tests.json). iPhone 18 Pro, iOS 27.3,
simulator 1DAE8B69-C8E6-4DF7-876D-ACE2BB96E449. Initial ревизия/логи имеют prefix initial-.
Это проверка изолированного core/store; production render и UI не проверялись.

## Диск и ресурсы

Ранее удалены свои transport iOS DerivedData/xcresult (~220 MB):
[входной учёт](../evidence/history/startup-and-disk.json). При передаче удалены ещё
**352.6 MiB** своих Mac scratch, history iOS DerivedData и двух xcresult:
[точные пути и объёмы](../evidence/history/disk-cleanup.json). Осталось около 12.48 GiB
свободного места на момент проверки. Не трогались чужие кэши, процессы и пользовательские медиа.
Компактные primary logs, exported summary/test tree, patch и SHA-256 сохранены.
Удалённые raw xcresult и build products по этим файлам полностью не восстанавливаются;
для новых бинарных диагностик понадобится повторный запуск. Существенных фактов только
в чате не осталось; живые handles/владение устройствами не переносимы.
Все reviewer завершены, активных своих build/test процессов нет; ручного UI управления
не было. Общие daemon/runner не останавливались. Provider counter/остаток 100 turns неизвестны.

## Продолжение

Все 71 входной файл, 24 stage-one и 4 transport source/test хеша повторно совпали;
добавлены только пять history файлов. [Снимок 76 файлов](../evidence/current-working-tree.json),
[checkpoint](../evidence/history/checkpoint.json), [manifest](../evidence/history/artifacts.json).
Нужна эта dirty рабочая папка; хеши не являются backup. Commit/push не выполнялись.

Следующий чат: обычный startup по README/STATE и сверка Git/хешей; затем ограниченный
этап подготовки engine adapter по AUDIO-FOUNDATION gates 1/3/4. Сначала определить и
проверить mixed-format/codec путь и контракт наблюдения реального рендера/доставки
интервалов (включая cadence 5 s, overflow и согласование удаления медиа). Production
Playback переключать после необходимых gates. Фон, физический iPhone, маршруты,
crossfade/EQ и длительная эксплуатация SQLite остаются открытыми. В текущем чате
новая разработка после передачи не начинается.
