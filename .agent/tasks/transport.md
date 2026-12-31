# Transport prepare/commit/cancel — gate 2

Обновлено: 2026-12-31, Europe/Moscow. **Gate 2 завершён** по явному запросу пользователя.
Часть [аудиоосновы](audio-foundation.md); production engine/store ещё не подключены.

## Вход и scope

- main, HEAD fcb574f45ec5c7880e3429ce10b78ae700f0dae7, индекс пуст; commit/push нет.
  Все **67** входных dirty SHA-256/Git statuses сохранены. Добавлены только четыре файла:
  [TransportTransition](../../Packages/ClickWheelKit/Sources/ClickWheelUI/TransportTransition.swift),
  [PlayQueue overload](../../Packages/ClickWheelKit/Sources/ClickWheelUI/PlayQueueTransition.swift),
  [portable tests](../../Packages/ClickWheelKit/Tests/ClickWheelUITests/TransportTransitionTests.swift),
  [PlayQueue tests](../../Packages/ClickWheelKit/Tests/ClickWheelUITests/PlayQueueTransitionTests.swift).
- [Входной снимок](../evidence/transport/input-working-tree.json),
  [прежний checkpoint](../evidence/transport/input-checkpoint.json),
  [проверенная source revision](../evidence/transport/source-revision.json),
  [полный diff новых файлов](../evidence/transport/implementation.patch).
- [Актуальный снимок 71 файла](../evidence/current-working-tree.json),
  [checkpoint](../evidence/transport/checkpoint.json). Ведущий — единственный писатель.
  Reset/clean/stash/uninstall не выполнялись, пользовательские медиа не затронуты.

## Решения и границы

- Generic reducer владеет полной value-copy очереди и current. Select на копии ровно один
  раз; preview хранит token/candidate/proposedQueue. iOS overload использует существующий
  PlayQueue.target с captured repeat/shuffle; inserted/edited/source сохраняются в копии.
- Preparing → ready → scheduled ещё не меняют живую очередь. Только receipt первого
  positive-gain frame коммитит один раз; token/generations/candidate проверяются.
- replace отменяет plan и обновляет transport generation. Изменения очереди, источника,
  библиотеки, sleep/settings/pause/seek/route проходят через этот вход. Caller передаёт
  возвращённый token renderer для остановки старого расписания.
- Разный advance требует явного cancel до новой подготовки, без потери cancel token.
  Expired plan terminal invalidated; token сохранён для renderer. UI Snapshot принимает
  fence isCurrent; команда после boundary использует уже отрендеренный current.
- Это control-side reducer одного сериализующего владельца, **не** realtime callback,
  не AVAudioEngine adapter. Реальный adapter обязан применять отмену/deadline до рендера
  кадра и доставлять boundary владельцу до следующей команды. Realtime channel и слышимый
  стык пока не проверены. В Playback reducer ещё не включён, Classic/Modern на старом пути.

## Выполненные проверки

- macOS, Xcode 27.3 / Swift 6.4.4, swift test со strict concurrency complete и
  warnings-as-errors: **30/30**, из них **11 transport**, compiler warnings 0, exit 0.
  [Команда/exit](../evidence/transport/macos-tests.json),
  [primary stdout](../evidence/transport/macos-tests.stdout.log),
  [stderr](../evidence/transport/macos-tests.stderr.log).
- Полный iOS package retry: **85/85**, failed/skipped 0, **16 новых transport/PlayQueue**,
  runtimeWarnings=[], exit 0; iPhone 18 Pro simulator iOS 27.3, deployment 26.
  [Команда/exit](../evidence/transport/ios-tests-retry.json),
  [primary xcresult summary](../evidence/transport/ios-retry-summary.json),
  [все тесты](../evidence/transport/ios-retry-tests.json).
  Временный полный bundle: /tmp/klang-transport-ios-retry-20261231.xcresult.
- FakeRenderer без звука/таймеров/Task.sleep проверяет планирование vs boundary,
  duplicate/stale callbacks, decoder fail, semantic invalidation, sleep, pause/resume,
  обе последовательности command/boundary и delayed UI. Реальный PlayQueue проверен на
  stable shuffle permutation/full state, manual wrap, repeat-one, отсутствие соседа и edits.
- Независимое fresh native [ревью](../evidence/transport/review.json) завершено:
  **существенных замечаний нет**. [Отчёт](../evidence/transport/reviewer-report.md).
  Reviewer прочитал четыре файла, точный diff, контракт, PlayQueue/advance, проверил хеши
  до/после. Сам не запускал тесты/сборки/устройство и ничего не писал.

## Неуспешная проверка и восстановление

Первый iOS run завершился TEST FAILED, назвал PlaybackTests.testImportDuplicateInvalidOfflineSeekAndQueue
и ENOSPC при сборе диагностики/xcresult. Bundle неполон, exit subprocess не успел сохраниться:
wrapper упал при записи JSON. [Первичный вывод и запись](../evidence/transport/ios-tests-first.json).
Затем server error остановил ход lead. При продолжении все 67+4 source хеша совпали,
на диске было 14 GiB, cleanup не выполнялся. [Проверка восстановления](../evidence/transport/resume-after-server-error.json).
Полный retry прошёл без изменений source; старую ошибку не выдавать за успешный run.

Прежний reviewer transport_review не сохранил final verdict; connected thread read вернул
только промежуточные сообщения. Новый reviewer transport_final_review завершил проверку.
Никакой количественный выигрыш времени/квоты не заявляется; обязательный review выполнен.

## Ресурсы и следующий шаг

Оба test run завершены, reviewer завершён; собственных активных процессов/детей нет.
Ведущий использовал только xcodebuild test; ручного UI/device управления не было. Общий
agent-device daemon PID 242 / runner PID 38150 на iPhone 17 не трогались. Перед будущим
UI нужны fresh device_list/device_open; physical/audio/motion/FPS приёмка остаётся открытой.

Следующий отдельный gate — history core/store с fake timeline: atomic Qualification/passID,
однократная legacy migration, restore/retry/deduplication, union по sessionID/timelineID,
write/schema/delete failures. Затем production engine adapter с отдельными gates.
Счётчик провайдера/остаток 100 model turns неизвестны; server error квоту не сбрасывает.
