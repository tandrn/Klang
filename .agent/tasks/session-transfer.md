# Передача Klang после engine probe

2027-01-01, Europe/Moscow. Подготовлено по [TRANSFER.md](../TRANSFER.md).
Этот чат завершает запись состояния и больше не начинает разработку. Следующий ведущий
принимает текущую рабочую папку; одинаковые файлы и общий симулятор имеют одного владельца.

## Точная рабочая версия

Репозиторий: /Users/danielzanyshov/Desktop/ipod_project/WheelPrototype.
Ветка main, HEAD fcb574f45ec5c7880e3429ce10b78ae700f0dae7, индекс пуст.
Commit/push/reset/clean/stash/install/uninstall ради передачи не выполнялись.
Нужен текущий dirty checkout: чистый clone/worktree не содержит незакоммичённую работу.
Хеши не являются backup. Пользовательская медиатека не читалась/не копировалась/не менялась.

[Snapshot85файлов](../evidence/current-working-tree.json),
[итог передачи](../evidence/transfer-checkpoint.json),
[входной engine checkpoint](../evidence/engine-handoff/input-engine-checkpoint.json).
Все83прежних файла совпали по SHA-256. Добавлены2внешних файла:
Verification/LabFrameProbe.swift и Verification/summarize_phone_fps.py; сохранены без правок,
не относятся к нашему engine scope и не являются evidence физической/FPS проверки.
summarize_phone_fps.py изменился извне и во время передачи; его последняя версия сохранена.
FPS helper файлы могут меняться параллельно: новый ведущий сверяет hashes и не принимает
владение ими автоматически. [External delta](../evidence/engine-handoff/external-changes-during-transfer.json).
Ещё раньше во время этапа извне изменились ModernLibrary.swift и prepare_phone_tests.py;
их версии совпали с предыдущим checkpoint. [External hashes](../evidence/engine-adapter/external-changes.json).
Сведения о старых67/76файлах и открытых P2 из прежней передачи заменены этой записью.

## Завершённый результат

[Engine adapter preparation](engine-adapter.md): семь новых verification файлов вне app target.
Короткие локальные синтетические fixtures декодируются в общий PCM маленькими блоками;
ограниченный C SPSC канал наблюдает source frames, control подтверждает успешный output.
Это offline эксперимент на Mac без вывода на аудиоустройство. Приложение остаётся на прежнем Playback.

- 6/6 mixed chains: PCM/ALAC/FLAC/AAC,44.1/48/96kHz, mono/stereo, output PCM error0.
- 5/5 observation checks: underrun, content silence/gain0, overflow, source/output errors.
  Найдено: engine может вернуть success при source error; добавлен отдельный error fence.
- TSAN20000blocks/1280000frames, diagnostics0; same-format regression12/12.
- Sample-only negative delay7frames даёт именно PCM mismatch0.2719279. Initial P2 о ложной
  чувствительности negative control исправлен, финальный reviewer подтвердил закрытие;
  новых существенных P1/P2 нет. Reviewer не запускал свои builds/tests/devices.
- Cadence5s проверен как sample deadline calculation, без HistoryRecorder/SQLite delivery.
  Normalized oracle разделяет PCMStream/Converter с adapter, native payload oracle отдельный.
- iOS26 simulator typecheck exit0; исполнения нового probe на iOS/физическом устройстве нет.

[Primary summary](../evidence/engine-adapter/verification-summary.json),
[render report](../evidence/engine-adapter/render-report.json),
[review](../evidence/engine-adapter/review.json),
[7source hashes](../evidence/engine-adapter/source-revision.json),
[полный patch](../evidence/engine-adapter/implementation.patch),
[контракт и ограничения](../../Verification/AudioFoundation/ENGINE-ADAPTER.md).

Ранее завершены изолированные [transport gate2](transport.md) и [history core/store](history.md).
Старые app/UI тесты не проверяют новые внешние UI правки. Весь этап2 пока открыт.

## Конкретное продолжение

Новый чат: AGENTS.md → README памяти → STATE → engine-adapter и audio-foundation;
сверить Git, snapshot85 и7engine source hashes. Затем взять один проверяемый этап:
**постоянная система аудиокадров для прохода, точная длительность и соответствие seek/restore**.
Нужно сохранять одну интерпретацию позиции/75% coverage при SRC, EOF и route reset.
После этого идут ordered command/cancellation fence на границе треков, реальная доставка
HistoryRecorder/SQLite с sample-driven cadence и согласованное staged удаление медиа.
Не включать production engine, пока не подтверждены необходимые интеграционные gates.
MP3 decoding, ADTS/WAV/AIFF matrix, realtime starvation/latency, фон/routes/interruptions,
физический iPhone, слышимые стыки, crossfade/EQ остаются открытыми. MP3 encoder не создал
fixture; это не свидетельство отсутствия decoder. Остановленную AX-задачу не возобновлять.

## Ресурсы и переносимость

Своих активных build/test/probe процессов, подагентов и занятых устройств нет.
Оба reviewer завершены; существенные результаты сохранены, только сообщений подагента не осталось.
Общий AgentDeviceRunner xcodebuildPID38150/daemonPID242 наблюдался и оставлен работающим;
это чужая session. Перед UI заново получить device_list/device_open и проверить владение.
Live handles/полная переписка автоматически не переносятся.

[Ресурсы передачи](../evidence/engine-handoff/startup-and-resources.json).
При передаче только hash/Git/patch/evidence/link/whitespace checks, без повторных builds/tests.
Runner уже удалил свои scratch; подтверждённый учтённый объём cleanup около295MiB,
но изменение общего free space включает стороннюю активность. [Cleanup](../evidence/engine-adapter/disk-cleanup.json).
Точные free bytes — в transfer checkpoint. Чужие кэши/симуляторы/данные не очищались.

Не восстанавливаются полностью по evidence: удалённые binaries, compiler caches, generated
fixture audio и прежние raw xcresult/build products. Для новой диагностики нужны повторные
запуски; исходники, команды, compact primary logs, результаты и ограничения сохранены.
Неизвестен provider counter/остаток100modelturns; передача не означает сброс или обход квоты.
