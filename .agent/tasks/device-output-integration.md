# Klang Lab: output / queue / history / media integration

2027-01-01, Europe/Moscow. Пользователь поручил продолжить остановленную другой сессией
работу, закончить и проверить её в Klang Lab, сохранить основной установленный Klang и
медиатеку, отправить все source changes на GitHub. **Ограниченный Lab блок завершён.**
Весь audio этап2 не закрыт; AX/OpenAI остаются отложенными.

## Версия, защита и evidence

Вход:main HEAD19e04d8f2256197480daa0d79e9ec45bb1736585, dirty443files, индекс пуст.
Remote main совпал с этим HEAD, последующих рабочих изменений на GitHub не было.
Вход полностью сохранён в ../evidence/device-output-final/input-sources.tar.gz,
input-manifest.json и input-tracked.patch. Прежние490transfer artifacts сохранены.

[Final primary](../evidence/device-output-final/verification-summary.json),
[замороженные исходники](../evidence/device-output-final/final-source-revision.json),
[финальное независимое ревью](../evidence/device-output-final/review.json).
[Публичный отчёт](../../Verification/AudioFoundation/DEVICE-OUTPUT.md),
[публичные результаты](../../Verification/AudioFoundation/device-results.json).
Точный итог публикации/remote SHA сохраняется отдельно в evidence после push.

Default ClickWheelUI больше не получает KLANG_DEVICE_AUDIO: основной путь Playback прежний.
Общие sources в пакете, Verification использует21symlinks; staged Lab добавляет dependency/
device define в свою копию. App/Info.plist, App entry и исходный project побайтно сохранены.
Только у Lab-копии Xcode tools задали bundle/display name; runner проверяет оба до install.
Device panel не видел physical iPhone после retry; пользователь отдельно разрешил devicectl
только для Lab. Основной bundle не запускали/не ставили, metadata apps до/после совпали;
пользовательские media не читали/не копировали/не меняли. Тестовые roots отдельные synthetic.

## Исправления после остановки

- Подтверждён holdOutput до закрытия render admission; final physical suite не повторил -50.
- Terminal drain error больше не теряет tail: owner/graph остаются в PendingClose, stopAndWait
  бросает ошибку, pause/stop/new play ожидают один finishing Task. После retry exact credit1.
- Library-edit gate запрещает новый play/start во время clear/delete; более новый pause
  подавляет stale resume. Очистка сохраняет migration marker и не восстанавливает legacy counts.
- Прямой unlink заменён staged deletion и startup recovery. Unrelated удаление проходит
  через active owner без остановки текущего graph. Общий report handler скрывает оба типа
  pending deletion, в том числе при ошибке после rename, обновляет index/queue/checkpoint.
- Import admission перед публикацией разрешает reincarnation лишь complete deletion после
  join всех старых writers/terminal history; незавершённый intent не сбрасывается.
- Исправлен Mac compile RemoteIO-only source; old normal iOS build проверен отдельно.

## Проверка

Один подписанный physical Lab executable: final-faults, final-codecs, final-library,
final-reopen, final-controls —5/5PASS, одинаковый SHA в summaries.
Шесть PCM/ALAC/FLAC/AAC fixtures, mono/stereo,3codec passes: boundaries5,credits6,internalGaps0,
error0,fault0. Live reorder ACB:starts1,boundaries2,gaps0,threshold1.5s из2s.
После process relaunch queue/position/pass восстановлены:counts3/1/1; clear persisted.
Repeat/playNext/sleepEnd/seek/shuffle PASS. Fault suite: retained tail/rejected clear/retry1,
play-select vs clear/newer pause, unrelated after-rename fault при running graph,
recovery двух intents с survivor и delete→same content import→play credit1.

Final iOS TSAN:72/72positive, failed/skipped0,runtimeWarnings[]. Два compiled negatives —
ровно по1specific expected failed XCTest; каждый run совпал194/194source hashes.
Mac59/59XCTest (45UI/store+14core). Unsigned default Release iOS build exit0, без install.
Независимые read-only reviewer закрыли все material findings; новых нет. Reviewer не
запускал сборки/устройства; первичные результаты проверил lead.

Во время работы были реальные diagnostic failures: ошибочное ожидание, что .8s pass уже
durable, затем обнаруженный concurrent-close busy, stale lookup при hidden pending track,
Mac RemoteIO compile и два review P2. Они исправлены и final suite прошёл. Ранний install
ещё строившегося Lab bundle был отклонён; успешная установка выполнена после build exit0.
Старые failed attempts сохранены в ignored evidence, не выдаются за passing results.

## Границы и завершение

Это проверка RemoteIO output return и модельной интеграции на physical iPhone17/iOS27.2.1.
Пользователь ответил «не слушал»; акустическая слышимость и полный ручной UI acceptance
не подтверждены. Реальные phone interruptions/routes/Bluetooth/длительный фон, MP3,
process-kill/power-loss, crossfade/EQ остаются отдельно. Весь этап2 не завершён.

Все неигнорируемые source/doc/memory changes опубликованы на GitHub main коммитом
`f1ed6fbf3c89435f68c5cdfb6f241611c772c572` (118 paths). После него — только итоговый
checkpoint памяти; точный итоговый HEAD/remote и clean status —
[publication.json](../evidence/device-output-final/publication.json). Ignored evidence
и build outputs не публикуются. Нового product scope автоматически не начинать.
Свой copied Lab workspace закрыт; свой scratch удалён после экспорта primary results,
final-lab-package.swift и build metadata. [Очистка](../evidence/device-output-final/resource-cleanup.json).
Чужие KlangQueue scratch/runner38150/iPhone17Simulator и пользовательские media сохранены.
Provider counter/остаток100turns неизвестны.
