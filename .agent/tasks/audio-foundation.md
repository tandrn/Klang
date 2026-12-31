# Этап 2: аудиооснова и подробная история

Обновлено: 2027-01-01, Europe/Moscow. Проектирование, same-format PCM-spike, transport
gate 2 и history core/store с fake timeline завершены. Mixed codec/output
[engine probe](engine-adapter.md) завершён с финальным ревью без новых P1/P2. **Весь этап 2 не завершён:**
production engine/real render integration, crossfade и EQ остаются впереди.

## Текущая рабочая версия

- main, HEAD fcb574f45ec5c7880e3429ce10b78ae700f0dae7, индекс пуст; commit/push нет.
- [Transport gate 2](transport.md) сохранил 67 входных dirty-файлов и добавил четыре.
  [History core/store](history.md) сохранил все **71** входных SHA-256 и добавил пять
  source/test файлов; **24** stage-one и **4** transport хеша повторно совпали.
  [Исторический history checkpoint](../evidence/history/checkpoint.json).
- Engine preparation добавил7verification файлов;74входных хеша прежние,2external правки
  сохранены. [Текущий снимок85файлов](../evidence/current-working-tree.json),
  [engine checkpoint](../evidence/engine-adapter/checkpoint.json).
- При передаче все83хеша engine checkpoint совпали; сохранены ещё2внешних FPS helper файла.
  [Передача](session-transfer.md), [transfer checkpoint](../evidence/transfer-checkpoint.json).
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
