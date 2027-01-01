# Проверки и границы подтверждения

Контрольная точка разработки: 2027-01-01. Числа ниже относятся к сохранённым ревизиям
соответствующих этапов. Они не заменяют проверки нового изменения или другого устройства.

## Klang Lab: выход и интеграция, 2027-01-01

Закрыт ограниченный блок Lab output/queue/history/media integration.
[Подробный отчёт](../Verification/AudioFoundation/DEVICE-OUTPUT.md),
[публичный результат и source hashes](../Verification/AudioFoundation/device-results.json).

- Физический iPhone17/iOS27.2.1, USB Release Lab: пять финальных suites на одном executable —
  codecs, live queue, reopen, controls, faults — PASS. По шесть codec fixtures в трёх
  проходах, internal gaps0/error0/fault0. История после перезапуска не удваивается.
- Проверены terminal-commit failure/retry, clear/admission race, unrelated deletion без
  остановки graph, recovery после rename fault и повторный импорт того же содержимого.
- 72/72 iOS Simulator XCTest с TSAN, failed/skipped0 и runtimeWarnings[]. Два compiled
  negatives дали по одному ожидаемому специфическому failed XCTest. По194hashes совпали.
- 59/59 Mac XCTest; unsigned Release iOS build exit0 без установки. Fresh independent
  reviews закрыли все существенные замечания; исходники после финального ревью не менялись.
- Новый движок только в staged Lab package. Основной установленный Klang не запускался/
  не переустанавливался; сведения о его установленном bundle до/после совпали. User media
  не читали/не меняли. App/Info.plist, App entry и исходный Xcode project побайтно сохранены.

Пользователь сигналы не слушал; акустическая слышимость не принята. Реальные hardware routes,
Bluetooth/фон/телефонные interruptions, MP3, power-loss, crossfade/EQ остаются отдельно.
Ниже сохранены результаты более ранних ревизий; их числа не суммируются с этим snapshot.

## Предыдущая проверка публикуемого snapshot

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
| Fixed pass frames и seek/restore | 21 codec/rate cases, 504/504 offline seek renders, PCM error 0; exact EOF, integer JSON, 75% на confirmed spans, coordinate negative обнаружен | Eager preflight и replay от начала; graph reset и rate planning, без hardware route changes и durable history delivery |
| Commands/cancellation fence | 189/189 offline cases, PCM error 0; 9 policy groups, exact before/at/after boundary ACK, repeated Resume сохраняет proposal; negative skip-invalidate обнаружен; TSAN 1 280 000 frames / 60 000 ordered events, loss 0 | Callback-entry admission snapshot; Late/backpressure явно отклоняются. Realtime delivery/deadlines и production не подключены |
| Confirmed output → HistoryRecorder/SQLite | 20/20 offline policy cases, PCM/ALAC/FLAC/AAC, cadence 5 s по source frames; before/after commit, retry, overflow, restore; causal early-durable negative обнаружен. Mac package 52/52 (history 22); iOS Simulator history 22/22, runtime warnings 0 | Один serial control owner, system SQLite и синтетические fixtures; новый engine/history writer в production не включены. Staged media deletion, realtime/hardware и длительный soak отдельно |
| Staged media deletion | Mac57/57, iOS Simulator27/27 с actual settings cleanup; deletion8/8, 28 fault scenarios, causal fence/input negatives. После final fix: history20, frame21/504, command189/9/TSAN, engine6/5/TSAN и same-format12; PCM error0, negatives/typechecks прошли, hashes совпали; final independent review без новых findings | Завершён ограниченный opt-in/offline gate; production не подключён. Process-kill/power-loss и physical acceptance не проверены |
| Hosted realtime adapter | Actual AVAudioEngine manual .realtime: 10policy groups и 6codec fixtures в непрерывном 48kHz graph, PCMerror0. C/ObjC/Swift host и C7groups/640000frames/30000events под TSAN; оба specific negatives, iOS26 C/ObjC compile/Swift typecheck прошли. Initial review P2 partial-output cleanup воспроизведён/исправлен; fresh final review закрыл его без новых findings | Engine output-return confirmation, без hardware output. Numeric owner; full PlayQueue/SQLite/media lifecycle, hardware deadlines и physical acceptance отдельно; production прежний |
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

Следующий изолированный adapter с фиксированной системой кадров и seek/restore:

~~~sh
python3 Verification/AudioFoundation/run_frame_mapping_probe.py
~~~

[Контракт и ограничения](../Verification/AudioFoundation/FRAME-MAPPING.md): точная PCM
длительность измеряется до EOF, checkpoint сохраняет кадр исходной системы прохода.
Свежий offline engine regression также повторён: mixed6/6, observation5/5, TSAN без
diagnostics, same-format12/12, iOS26typecheck0. Новые результаты лежат локально в
.agent/evidence/frame-mapping; это не новая app/UI/физическая проверка.

Ordered command/cancellation bridge и control-owner probe:

~~~sh
python3 Verification/AudioFoundation/run_command_fence_probe.py
~~~

[Контракт команд](../Verification/AudioFoundation/COMMAND-FENCE.md) описывает admission,
generation, ACK, отказ при переполнении и offline пределы. Свежие регрессии этого этапа:
frame504/504/error0 и engine6/6/faults5/5/TSAN/same-format12/12, iOS26typecheck0.
Primary logs и source hashes сохраняются в .agent/evidence/command-fence.

Confirmed offline output через настоящий Recorder и SQLite:

~~~sh
python3 Verification/AudioFoundation/run_history_delivery_probe.py
~~~

[Контракт доставки](../Verification/AudioFoundation/HISTORY-DELIVERY.md): точная sample
cadence, ACK/terminal flush, applied/durable cursors, ограниченные retries и buffer,
стабильные batch IDs и восстановление по SQLite/media fingerprint. Incoming muted
prefix и серия rejected Arm проверены отдельными actual-render регрессиями после
независимого ревью. Свежие frame21/504 и command189/9/TSAN регрессии также прошли.
Локальные primary results и hashes: .agent/evidence/history-delivery.

Для package tests на iOS Simulator выбрать доступный destination в Xcode и схему
ClickWheelKit-Package. Для UI-сценариев — схему WheelPrototype и отдельную тестовую медиатеку.
Не удалять основную установленную копию приложения ради проверки.

Staged media deletion реализован изолированно; production пока использует прежний Playback:

~~~sh
python3 Verification/AudioFoundation/run_media_deletion_probe.py
~~~

Mac57/57 и iOS Simulator27/27, включая actual LibrarySettings cleanup; deletion probe8/8,
28before/after action/commit fault scenarios в package tests, оба causal negatives
и iOS26 typecheck прошли. Independent final review закрыл converter-input cancellation P2.
**Ограниченный opt-in/offline gate завершён:** после конечной правки PCMStream/
PassPCMReader последовательно повторены history20/20, frame21/504, command189/9 и
engine6/5, оба C TSAN stress и same-format12/12. PCM error0; все четыре specific negatives,
iOS26 typechecks и source hashes проверены, compiler/TSAN warnings0. Исходники не менялись;
retained package/deletion результаты и ревью сверены с текущей ревизией.
[Контракт и ограничения](../Verification/AudioFoundation/MEDIA-DELETION.md). Injected
faults/reopen не проверяют process termination или power loss; production/hardware/physical
acceptance остаются открытыми. Primary evidence/hashes сохранены локально в
.agent/evidence/media-deletion, свежие прогоны — в четырёх *-final-regression directories;
[задача и checkpoint](../.agent/tasks/media-deletion.md).

Изолированный hosted realtime adapter:

~~~sh
python3 Verification/AudioFoundation/run_realtime_adapter_probe.py
~~~

[Контракт](../Verification/AudioFoundation/REALTIME-ADAPTER.md): cached ObjC/C realtime
render block, whole receipts после полного успешного output, bounded admission/retry,
unknown ACK → stop/quiescence и новая эпоха графа. Ошибочный/частичный output полностью
обнуляется по исходным host buffers. Тест с ненулевым последним кадром и отдельный
negative обнаруживают прежний partial-cleanup defect. Fresh history20/frame21+504/
command189/9/TSAN/engine6+5/TSAN/same-format12/deletion8 regressions прошли, source
hashes совпадают. Application/package source не менялись; прежние Mac57/iOS27 package
checks повторно не запускались. Local primary evidence — .agent/evidence/realtime-adapter.
Ограниченный hosted realtime gate завершён; fresh independent review закрыл P2 и не нашёл
новых существенных findings. Production и physical/hardware integration остаются отдельными gates.

Изолированная интеграция настоящих PlayQueue/transport reducer с hosted realtime:

~~~sh
python3 Verification/AudioFoundation/run_queue_transport_probe.py
~~~

[Контракт](../Verification/AudioFoundation/QUEUE-TRANSPORT.md): точные объявления
production queue/overload и настоящий reducer исполняются с явно отмеченными
dependency shells для Track.id/AlbumID/settings fields. Полная очередь с private
metadata коммитится только по подтверждённой positive boundary; semantic edits — по
matching ACK в render-порядке. Один intent/Busy, edit/seek→paused→explicit refill/Resume,
sleep EOF/deadline и общий versioned snapshot для будущих Classic/Modern consumers.
20policy groups/6codec fixtures в одном realtime graph, PCM обоих channels error0;
TSAN чист,14expected exits и3specific causal negatives прошли, iOS26typecheck0.
Initial review P2: Resume снимал pending endOfTrack sleep; actual reproduction, fix
и отдельный negative сохранены. Fresh final independent review закрыл P2 без новых material
findings; ограниченный hosted queue/reducer gate завершён.
Fresh realtime regression:18expected exits/10groups/6fixtures/error0, C640000frames/
30000ordered events/loss0 под TSAN; оба negatives и iOS C/ObjC compile/typecheck прошли.
Пять predecessor manifests19/10/14/7/21 совпали, эти gates не перезапускались.
Production/package source прежние. Полная iOS модель, app/UI/device/hardware execution
не проверялись. Локальные primary evidence: .agent/evidence/queue-transport;
[запись задачи](../.agent/tasks/queue-transport.md).

Изолированный decoder/refill coordinator с полными настоящими iOS-моделями:

~~~sh
python3 Verification/AudioFoundation/run_decoder_refill_probe.py --destination <simulator-UUID>
~~~

[Контракт](../Verification/AudioFoundation/DECODER-REFILL.md): полный ClickWheelKit
копируется во временный test workspace с неизменными production Sources. Настоящие
Track/AlbumID/CollectionFilter/LibrarySettings/PlayQueue/reducer исполняются на iOS;
новые decoder actor и MainActor coordinator остаются в Verification. Один pump/task,
два readers, bounded copied packets, Full retention и проверка revision после await.
Invalidate ACK фиксирует actual pass/generation/source; prebuffer считает кадры,
затем Resume ACK. Pass domain не меняется через seek/refill; EOF требует confirmed tail.

Final primary: **27/27 iOS Simulator tests под TSAN** (18новых+9existing queue),
failed/skipped0, runtimeWarnings0;6PCM/ALAC/FLAC/AAC fixtures, оба channels/error0.
Два отдельно скомпилированных negative variants дают3конкретных expected XCTest failures:
stale open/read после invalidation и потеря канонического PCM при Full.
Initial independent review2P2 (Resume во время open, paused seek) воспроизведены actual
failed tests, исправлены и защищены новыми passing tests. Fresh final independent review
закрыл оба P2 без новых material findings; ограниченный iOS/hosted gate завершён.
Fresh queue20groups/6fixtures/14expected exits и realtime10groups/6fixtures/18exits,
C640000frames/30000events/loss0 под TSAN прошли, PCMerror0.

Root console log в этом xcresult отсутствует с точным known diagnostic; runner сохраняет
его статус, action log, test summary/tree и source hashes. Primary evidence локально в
.agent/evidence/decoder-refill; [задача](../.agent/tasks/decoder-refill.md).
Production/package sources и Xcode project сохранены, Klang не переустанавливали,
user media не открывали. Это hosted output-return, без hardware delivery/audibility,
AVAudioSession/production Playback/UI integration, общего durable history/media lifecycle,
hardware clock/deadline/route/background/interruptions и physical acceptance.

Общий hosted lifecycle подтверждённой истории, SQLite и медиа:

~~~sh
python3 Verification/AudioFoundation/run_lifecycle_probe.py --destination <simulator-UUID>
~~~

[Контракт](../Verification/AudioFoundation/AUDIO-LIFECYCLE.md): один control owner
соединяет real iOS decoder/queue, whole-receipt history staging, bounded Recorder/SQLite
и registered media permits. Запись SQLite не выполняется при приёме render receipt.
Удаление current/prepared/queued track закрывает весь изолированный epoch: actual host
detach/join/stop и освобождение readers, затем подтверждение exact terminal batch commit,
только потом staged deletion. Автоматического продолжения после удаления нет. Удаление
трека вне очереди сохраняет playback. Restore перепроверяет exact media domain под permit
и делает bootstrap seek до source0 PCM; новая timeline содержит явный restart gap.

Final **70/70 iOS Simulator tests под TSAN**:16lifecycle+18decoder+22store+5deletion+9queue,
failed/skipped0/runtimeWarnings0. Шесть PCM/ALAC/FLAC/AAC fixtures, оба channels/error0.
Проверены commit faults/unknown reply, backpressure, suspended reader deletion, restore
и changed media, reopen deletion stages, manual skip/silent edit и точный SQLite credit.
Оба compiled causal negatives дали конкретные ожидаемые failed tests. Свежие offline
history20, queue20groups/6fixtures и numeric realtime10groups/6fixtures/Cstress640000frames/
30000events/loss0 прошли; все53expectedstatuses/source hashes совпали. Initial review
выявил P2 ранних команд и совместимости numeric consumer; оба воспроизведены, исправлены
и закрыты fresh final review без новых material findings. Legacy API сохранён.

Локальные первичные результаты: .agent/evidence/lifecycle-owner;
[задача](../.agent/tasks/audio-lifecycle.md). Production/package144files и Xcode project
не менялись в этом этапе; ранняя dirty работа сохранена. Klang не ставили/не запускали,
user media не читали/не меняли. Это hosted48kHz/output-return gate; hardware audibility,
production activation и process-kill/power-loss этой проверкой не установлены.

## Что ещё предстоит

- Перенос fixed pass domain в production: ограничение задержки preflight/seek и реальные
  route resets при неизменной системе source frames; offline reference уже проверен.
- Реальный adapter в приложении: подготовка соседа и перенос проверенного offline command
  fence в realtime output, включая безопасный admission/retry/graph stop и clock deadlines.
- История из подтверждённого production output, durable cadence и согласованное удаление медиа.
- MP3 decoding, ADTS AAC, WAV/AIFF container matrix и нестандартные channel layouts.
- Фон, interruptions, смена аудиовыходов, задержка и слышимые стыки на физическом iPhone.
- Crossfade, headroom, частотная характеристика EQ и итоговые проверки обоих интерфейсов.

Сырые локальные логи, записи экранов и машинные checkpoint-файлы не публикуются в Git.
После клонирования эту таблицу следует читать как отчёт о прежних проверках; новый результат
получается новым запуском на конкретной ревизии. Рабочие записи доступны в [.agent](../.agent/README.md).
