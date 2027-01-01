# Этап 2: аудиооснова и подробная история

Обновлено: 2027-01-01, Europe/Moscow. Текущее продолжение реального аудиовыхода/интеграции
ограничено [Klang Lab](device-output-integration.md); основной установленный Klang сохранён.
Общие источники теперь в пакете, default Playback прежний, device define только в staged Lab.
Весь этап 2 открыт: hardware routes/background/phone interruptions, MP3, crossfade/EQ
и полная физическая приёмка остаются отдельно. Ниже — история этапов.

 Проектирование, same-format PCM-spike, transport
gate 2 и history core/store с fake timeline завершены. Mixed codec/output
[engine probe](engine-adapter.md) завершён с финальным ревью без новых P1/P2. **Весь этап 2 не завершён:**
production engine/real render integration, crossfade и EQ остаются впереди.
Следующий [fixed pass frame/seek/restore этап](frame-mapping.md) также завершён offline:
21cases/504seek renders, PCMerror0, финальное независимое ревью без P1/P2.
Затем [commands/cancellation fence](command-fence.md):189cases/9policy groups/error0,
initial P2 repeated Resume исправлен, fresh final review подтвердил закрытие без новых P1/P2.
[Confirmed spans → HistoryRecorder/SQLite](history-delivery.md) теперь завершён offline:
20 policy cases, Mac52/history22, iOS history22, initial P2 исправлены и закрыты fresh review.
[Staged media deletion/fault injection](media-deletion.md) также завершён opt-in/offline.
Текущий HEAD и рабочие изменения — в STATE и
[передаче](session-transfer.md); данные ниже исторические.

## Рабочая версия предыдущих этапов

- main, HEAD fcb574f45ec5c7880e3429ce10b78ae700f0dae7, индекс пуст; commit/push нет.
- [Transport gate 2](transport.md) сохранил 67 входных dirty-файлов и добавил четыре.
  [History core/store](history.md) сохранил все **71** входных SHA-256 и добавил пять
  source/test файлов; **24** stage-one и **4** transport хеша повторно совпали.
  [Исторический history checkpoint](../evidence/history/checkpoint.json).
- Engine preparation добавил7verification файлов;74входных хеша прежние,2external правки
  сохранены. [Текущий снимок85файлов](../evidence/current-working-tree.json),
  [engine checkpoint](../evidence/engine-adapter/checkpoint.json).
- При передаче все83хеша engine checkpoint совпали; сохранены ещё2внешних FPS helper файла.
  [Исторический transfer checkpoint](../evidence/transfer-checkpoint.json). Текущая
  [передача](session-transfer.md) заменяет прежние Git/resource сведения.
- Reset/clean/stash/uninstall не выполнялись. Пользовательская медиатека не читалась,
  не копировалась и не менялась. Хеши не являются backup; нужен текущий dirty checkout.

## Принятый контракт

- [AUDIO-FOUNDATION](../../AUDIO-FOUNDATION.md): prepare/commit по token/generation без
  ранней мутации очереди; target выбирает на value-copy один раз, сохраняются candidateID
  и proposedQueue. Старые callbacks не меняют current. AVAudioEngine/две deck и SQLite —
  кандидаты; нынешний AVAudioPlayer по-прежнему открывает соседа после finish delegate.
- SQLite — единственный authority новых Qualification, уникальных по passID, в одной
  транзакции с intervals/pass/checkpoint. Count/last вычисляются из legacy baseline +
  Qualification; settings.listening после перехода legacy-only без второго increment.
- Legacy import + маркер атомарны и однократны; неизвестный исход commit не включает
  legacy writer. Старый counted=true получает durable policy legacyAlreadyCounted.
- Heard interval содержит sessionID/timelineID/UTC anchor. Union только внутри одной пары,
  затем сумма длительностей. Restart/clock reset открывает новый timeline, crossfade deck
  используют общий; UTC jump меняет anchor. Минуты собираются после порога 75%.
- Оба прежних P2 закрыты на уровне контракта независимым ревью:
  [final history review](../evidence/audio-foundation/history-contract-review.json),
  [точная ревизия контракта](../evidence/audio-foundation/contract-revision.json).
  Старое прерванное [ревью](../evidence/audio-foundation/review.json) — историческое.

## Transport gate 2

- Изолированный value reducer + iOS PlayQueue overload: prepare → ready → schedule →
  commit на первом positive-gain frame, cancel/replace, terminal invalidation, delayed UI
  fence. Полная копия PlayQueue сохраняет source/inserted/edited и одну shuffle permutation.
- Fake renderer и реальные PlayQueue tests подтверждают stale/duplicate callbacks, semantic
  edits, manual/repeat/shuffle/sleep/pause/decoder failures и команды до/после boundary.
- Mac **30/30** (11 transport), warnings 0; полный iOS retry **85/85** (16 новых),
  failed/skipped 0, exit 0. [Проверки и primary evidence](transport.md#выполненные-проверки).
  [Независимое ревью](../evidence/transport/review.json): существенных замечаний нет.
- Первый iOS run неуспешен: ENOSPC, неполный xcresult, затем server error. Все source
  сохранены, полный retry на той же ревизии зелёный; cleanup не потребовался. См. задачу.
- Reducer ещё не подключён к Playback. Single owner/realtime channel, pre-render
  cancellation/deadline и порядок boundary/commands реального adapter остаются gates.

## Сохранённый PCM-spike

- [SeamProbe.swift](../../Verification/AudioFoundation/SeamProbe.swift): Mac offline manual
  rendering, диагностические PCM buffers/CAF без выхода/медиатеки; Xcode 27.3/27C47,
  macOS 27.2.1, Swift 6 / strict concurrency complete / warnings as errors.
- **12/12, max error 0, exit 0**, stderr пуст; 44.1/48/96 kHz × mono/stereo × buffer/file,
  одинаковые форматы, EQ bypass. Gap 7 кадров обнаружен (ожидаемый exit 1). iOS 26 simulator
  typecheck exit 0; исполнения probe на iOS нет. В transport этапе probe не перезапускался.
  [Summary](../evidence/audio-foundation/verification-summary.json),
  [primary run](../evidence/audio-foundation/seam-run.json),
  [negative](../evidence/audio-foundation/seam-negative-control.json),
  [typecheck](../evidence/audio-foundation/ios26-typecheck.json).
- Это не gapless iPhone; compressed/mixed-format/crossfade/EQ response, фон/маршруты/
  interruptions и физическое устройство не проверены. Нового UI regression batch не было;
  прежние stage-one UI subset 4/4 и Release exit 0 не проверяют новую engine integration.

## History core/store — fake timeline gate 3

- [Реализация и проверки](history.md): SQLite actor, Qualification once/passID, coverage
  75%, атомарные checkpoint/legacy import, restore/deduplication, per-timeline union,
  UTC clipping, deletion tombstones и bounded retry с явными gaps. Production не подключён.
- Mac **49/49**, history **19/19**; iOS Simulator history **19/19**, exit 0, failed/skipped 0,
  runtime warnings пуст. Реальный SQLITE_FULL через лимит страниц, fixture 1000 intervals
  меньше 2 MB; это не проверка длительной эксплуатации.
- Два initial P2 исправлены; независимое [итоговое ревью](../evidence/history/review.json)
  подтвердило закрытие и не нашло новых существенных P1/P2 в точной frozen revision.

## Engine preparation и следующий gate

[Ограниченный engine probe](engine-adapter.md): 6/6 mixed PCM/ALAC/FLAC/AAC цепочек,
output error0; 5/5 observation checks, TSAN1280000frames, same-format12/12, iOS26 typecheck.
Output success оказался недостаточным при source error; добавлен source error fence.
Sample-only negative delay7frames даёт конкретный PCM mismatch.
[Финальное ревью](../evidence/engine-adapter/review.json) закрыло prior P2 negative control,
новых существенных P1/P2 нет; source hashes/patch совпали.
Это offline/sample deadline calculation, без HistoryRecorder/SQLite delivery. MP3 untested.
Frame domain, boundary commands и staged deletion описаны в probe doc; production и
физические проверки остаются gates. Прежний Playback остаётся активным.
Не возобновлять остановленную AX-задачу. Физическая приёмка lyrics/motion/120 fps и
звука/haptics остаётся открытой. Своих build/test процессов и активных reviewer нет, ручного
UI управления не было; общий runner/daemon не трогались. Свои временные сборки удалены:
[учёт диска engine](../evidence/engine-adapter/disk-cleanup.json). Счётчик/остаток квоты неизвестны.

## Confirmed render spans → durable History delivery

[Ограниченный gate](history-delivery.md) завершён: actual successful offline output
через Recorder в SQLite, sample cadence5s, ACK/boundary/EOF flush, bounded retry/buffer,
commit receipts и отдельные applied/durable cursors. Unknown commit outcome разрешается
idempotent retry; restore требует exact pass/media domain и SQLite revision, новый
session/timeline и явный restart gap. Production остаётся на прежнем Playback.
20policy cases, specific early-durable negative, fresh frame21/504 и command189/TSAN
регрессии, Mac52/52 (history22), iOS history22/22, typecheck0. Initial review нашёл два P2;
actual reproductions/fixes и fresh final review закрыли оба без новых actionable findings.
См. [контракт](../../Verification/AudioFoundation/HISTORY-DELIVERY.md) и task для primary evidence.
Staged media deletion/fault injection реализован следующим ограниченным этапом; статус ниже.
Realtime/hardware и все непроверенные gates выше сохраняются.

## Staged media deletion — ограниченный offline gate завершён

[Задача и primary evidence](media-deletion.md): opt-in actor/root, bounded intent/lease
admission, durable SQLite stages, confirmed ACK/history drain и reader release до staging,
atomic tombstone/purge, settings cleanup/unlink, explicit retry/reopen. Production остаётся
на прежнем Playback. Mac57/57, iOS27/27 с actual LibrarySettings, deletion8/8 +28injected
fault scenarios, specific fence/input negatives и typecheck0. Final independent review
закрыл P2 repeated converter-input cancellation; новых actionable findings нет.
После final fix заново прошли history20, frame21/504, command189/9/TSAN и
engine6/5/TSAN/same-format12; PCMerror0, expected negatives/typechecks прошли, source
hashes совпадают. Исходники при финальных регрессиях не менялись. Завершён
[verification contract](../../Verification/AudioFoundation/MEDIA-DELETION.md), docs/memory/checkpoint.
Process kill/power loss, production/realtime/hardware/physical acceptance не проверены.
Новый gate автоматически не начинать; AX и подготовка OpenAI остаются отложенными.

## Hosted realtime adapter — ограниченный gate завершён

[Задача и evidence](realtime-adapter.md): cached ObjC/C manual-realtime engine block,
bounded whole output receipts, serial numeric transport owner, finite Late/full retries,
unknown ACK/fault → atomic stop admission → quiescence → engine.stop; новый epoch
восстанавливает явно переданную confirmed source position. Application/package source
не менялись. Production остаётся прежним. [Контракт](../../Verification/AudioFoundation/REALTIME-ADAPTER.md).
Actual realtime10policy groups/6codec fixtures в непрерывном графе, PCMerror0; C7groups/
7failure modes/640000frames/30000events и actual C/ObjC/Swift host под TSAN, оба causal
negatives, iOS26 C/ObjC compile/Swift typecheck прошли. Свежие history20/frame21+504/
command189/9/TSAN/engine6+5/TSAN/same-format12/deletion8 regressions также прошли, inputs
после fixes неизменны. Initial independent P2 partial-output cleanup воспроизведён с
ненулевым lastSample и исправлен; fresh final review закрыл P2 без новых material findings.
Следующий отдельный gate — full PlayQueue/Playback/history/media lifecycle integration
и hardware output/clock/deadline/route/background acceptance. Не начинать автоматически;
production activation, crossfade/EQ/MP3/fast seek/UI/physical acceptance ещё впереди.

## PlayQueue / reducer + hosted realtime

Пользователь поручил [изолированный gate](queue-transport.md). Реальный PlayQueue с private
metadata и настоящий reducer/overload подключены к post-validation whole-receipt transaction
в verification-only owner. Next/previous, shuffle/repeat, edits, seek, sleep и Busy проверены
в20groups/6codec fixtures/error0 под TSAN;14expected primary exits/3specific negatives/
iOS26typecheck. Fresh numeric regression18exits/10groups/6fixtures/error0/Cstress также
прошёл; остальные predecessor manifests неизменны. Initial independent review выявил
P2 premature sleep reset на Resume; actual reproduction/fix и causal negative сохранены.
Fresh final independent review закрыл P2, новых material findings нет. Hosted gate завершён.
Production и package sources не менялись. Edit/seek останавливаются на paused до явного
refill/Resume; reserved deadline занимает единственный intent. Полная iOS/app model,
Playback/refill orchestration, SQLite/media lifecycle и hardware/physical ещё открыты.

## Изолированный decoder/refill с настоящими iOS-моделями

Пользователь поручил [следующий gate](decoder-refill.md). MainActor coordinator
компонует прежний owner с decoder actor, exact token/generation/source refill,
bounded Full/stale completion/cancellation и invalidate→ACK→refill→Resume.
Temporary full-package tests исполняют настоящие Track/AlbumID/CollectionFilter/
LibrarySettings/PlayQueue/reducer без fixture shells. Final primary27/27iOS TSAN
(18новых+9queue),6fixtures/error0 обоих channels;3new causal failed cases ожидаемы.
Свежие queue20groups/6fixtures и realtime10groups/6fixtures/Cstress error0 также прошли.
Initial review2P2 воспроизведены и исправлены; fresh final independent review закрыл оба
без новых material findings. Ограниченный iOS/hosted decoder/refill gate завершён.
Production прежний; общий SQLite/history/media lifecycle и hardware/physical не приняты.

## Общий hosted history / SQLite / media lifecycle

Пользователь отдельно поручил [следующий ограниченный gate](audio-lifecycle.md). Единый
MainActor owner связывает decoder/refill и actual iOS queue с транзакционной whole-receipt
историей, bounded staging/Recorder/SQLite и leased staged deletion. Delete queue participant
останавливает весь isolated epoch; exact terminal commit предшествует staging. Restore
перепроверяет media под permit до bootstrap seek/refill. Production не переключён.
Final70/70iOS TSAN,6codec fixtures/error0; оба compiled causal negatives specific. Fresh
history20/queue20groups/RT10groups+Cstress/typechecks прошли,53expectedstatuses/source
hashes совпали. Два P2 startup admission/legacy consumer API воспроизведены и исправлены;
fresh final review закрыл оба без новых material findings. Дополнительный integrated
manual skip/silent edit → exact SQLite test закрыл coverage gap. Hosted gate завершён;
production activation, hardware/audibility/physical, process-kill/power-loss, clocks/routes/
background/interruptions, MP3/fast seek/crossfade/EQ остаются открыты. Следующего поручения нет.
