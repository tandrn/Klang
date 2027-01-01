# Decoder/refill coordinator — изолированный iOS/hosted gate завершён

2027-01-01, Europe/Moscow. Пользователь поручил coordinator с настоящими iOS-моделями.
Реализация, финальные проверки и fresh independent review завершены. Production
остаётся на прежнем Playback; AX/OpenAI отложены, рабочая версия и user media сохранены.

## Вход и реализация

- main HEAD19e04d8f2256197480daa0d79e9ec45bb1736585, индекс пуст; commit/push нет.
  Вход399/399working и405/405transfer evidence совпал; все manifests и reverse patch0.
  [Input checkpoint](../evidence/decoder-refill/entry-checkpoint.json),
  [manifest](../evidence/decoder-refill/input-working-tree.json),
  [input patch](../evidence/decoder-refill/input-working.patch).
- Новые executable файлы только Verification/AudioFoundation: RefillDecoder,
  DecoderRefillCoordinator, DecoderRefillTests и runner. Existing RealtimeQueueOwner
  получил только immutable ACK fields и stop forwarder. [Контракт](../../Verification/AudioFoundation/DECODER-REFILL.md).
- MainActor владеет queue/receipts/bridge producer; actor владеет AVAudio decoder/
  borrowed buffers. Один pump/task,2readers, bounded copied packets,4publications/pump.
  Full удерживает тот же пакет; stale successes/errors после await не имеют authority.
- Invalidate ACK фиксирует exact current/token/generation/source; surviving pass
  domain сохраняется через reopen и сравнивается целиком. Refill считает кадры, затем
  Resume ACK. Manual next/previous выбирается после ACK от actual current; repeated
  Resume при playing идемпотентен; paused seek использует retained domain.
- Decoder EOF и starvation не меняют confirmed EOF/sleep. End-of-track переживает
  edit/seek/refill; confirmed finish одноразово снимает его. Новый coordinator
  явно отвергает sleepDeadline; прежний held-host deadline API остаётся отдельным.
- Temporary full ClickWheelKit copy исполняет настоящие Track/AlbumID/CollectionFilter/
  LibrarySettings/PlayQueue/reducer без extraction/shells.144/144package files exact;
  production/package sources, project, прежние tests/runners/ROADMAP/media не менялись.

## Primary evidence, regressions и review

- [Final primary](../evidence/decoder-refill/primary-final/verification-summary.json):
  **27/27iOS Simulator tests под TSAN** (18новых+9existing queue),failed/skipped0,
  runtimeWarnings[].6PCM/ALAC/FLAC/AAC fixtures/оба channels/error0.
- Покрыты Full/stale open/read/input cancellation,6skip boundary cases,5seek generations,
  repeat-one/repeated Resume, sleep/EOF, queue/settings metadata, changed-media и
  unknown outcome, paused cleanup, suspended stop и оба review regressions.
- [Stale negative](../evidence/decoder-refill/negative-stale-final/verification-summary.json):
  2expected failed XCTest cases с specific stale-command assertion.
  [Full negative](../evidence/decoder-refill/negative-full-final/verification-summary.json):
  1expected failed case с specific missing canonical PCM assertion.
- Fresh [queue regression](../evidence/decoder-refill/queue-regression/verification-summary.json):
  14/14statuses,20groups/6fixtures/error0 TSAN,3specific negatives+iOS26typecheck.
  Fresh [realtime regression](../evidence/decoder-refill/realtime-regression/verification-summary.json):
  18/18statuses,10groups/6fixtures/error0 TSAN; C7groups/7failure modes/3boundaries/
  640000frames/30000events/loss0,2negatives+iOS C/ObjC compile/typecheck.
- [Audit](../evidence/decoder-refill/verification-audit.json):47expected command exits
  (включая exports),13frozen+166/166three iOS sources+24queue+21RT hashes совпали.
  Root console недоступен с точным known error; action log/summary/tree сохранены,
  unexpected export/sanitizer/runtime diagnostics нет. Older Mac57/iOS27 history/
  deletion suites не повторяли: package sources неизменны.
- Initial narrow run обнаружил short first seek packet68frames: исправлен frame
  prebuffer. [Initial review](../evidence/decoder-refill/review-initial.json) нашёл2P2:
  repeated Resume/open и paused seek. [Actual reproductions](../evidence/decoder-refill/review-p2-reproduction/test-results-summary.json)
  дали2specific failures; оба исправлены и защищены финальными passing tests.
- **Fresh final independent review закрыл оба P2, новых material findings нет**:
  [review](../evidence/decoder-refill/review.json).13/13freeze и primary hashes совпали;
  код после review не менялся. Researcher/оба reviewers completed read-only;
  своих builds/tests/devices они не выполняли. Investigation/review нашли реальные
  traps/2P2; shared-write conflicts не было, экономия времени/стоимости не измерялась.

## Сохранность, ограничения и следующие действия

[Final checkpoint](../evidence/decoder-refill/checkpoint.json),
[manifest](../evidence/decoder-refill/final-working-tree.json),
[полный patch с untracked](../evidence/decoder-refill/final-working.patch).
Current dirty checkout обязателен; hashes не backup. Invocation-owned scratch/products
удалены, compact logs/JSON/source manifests сохранены; shared caches/helpers/media не
удалялись. Lead использовал отдельный iPhone18Pro Simulator27.3, Klang не ставил/
не запускал; чужой runner38150/iPhone17 сохранён. [Resource audit](../evidence/decoder-refill/resources.json).
Provider counter/остаток100turns неизвестны.

Это explicit hosted output-return, без hardware delivery/audibility. Общая аудиооснова
открыта: production Playback/UI/AVAudioSession activation, общий HistoryRecorder/SQLite/
media lifecycle и leases, process-kill/power-loss, hardware clocks/deadlines/routes/
background/interruptions, MP3/fast seek/crossfade/EQ и physical acceptance ещё впереди.
Ближайший предлагаемый gate — общий lifecycle owner confirmed history/SQLite/staged
media deletion; он не начат, отдельного поручения пока нет. AX и OpenAI не возобновлять.

## Передача в следующий чат

2027-01-01: [актуальная передача](session-transfer.md) и
[checkpoint с полным patch](../evidence/session-transfer-decoder-refill/checkpoint.json).
Перед передачей исходники/review/evidence сверены; при передаче изменены только три
memory-файла. Закрытый decoder/refill scope прежний; следующий lifecycle gate не начат
и требует отдельного поручения. Старый чат прекращает изменения после передачи.
