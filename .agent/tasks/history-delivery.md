# Confirmed spans → HistoryRecorder/SQLite

2027-01-01, Europe/Moscow. **Ограниченный offline integration gate завершён.**
Production остаётся на прежнем Playback. Общий этап аудиоосновы ещё открыт.

## Вход и сохранность

main / 19e04d8f2256197480daa0d79e9ec45bb1736585, индекс пуст. Совпали 216/216 hashes
из последнего iphone15-install manifest и сохранённые SHA manifest/patch. Входные
29 dirty paths сохранены; commit/push/reset/clean/stash не выполнялись.
[Входной manifest](../evidence/history-delivery/input-working-tree.json).
Изменены History.swift/HistoryRecorder.swift/HistoryStore.swift, HistoryStoreTests.swift,
verification-only CommandFenceHarness.swift; добавлены ConfirmedHistoryDelivery.swift,
HistoryDeliveryProbe.swift, runner и [контракт](../../Verification/AudioFoundation/HISTORY-DELIVERY.md).
Прежние FPS helpers, app Playback/project и пользовательская медиатека не трогались.

## Реализация и зафиксированная политика

- Только успешный полный offline output + source-fault fence выдаёт immutable receipt
  с epoch/rate/output range. Adapter проверяет целиком в value-copy перед admission.
  Whole duplicates/stale/closed epochs не создают время. Потерянная/частичная доставка
  закрывает epoch на прежнем confirmed prefix и записывает invalidRenderDelivery gap.
- Deadline = 5 × integer sampleRate подтверждённых source frames; блок делится точно
  по sample clock. Positive-gain source, включая PCM silence, даёт heard intervals;
  muted двигает свою позицию/cadence без heard credit. Output silence не двигает source.
  Incoming muted prefix сохраняет semantic current до first-positive Boundary.
- Transport только по matching applied ACK: pause/seek/resume и другие fences,
  pass boundary, EOF/закрытие epoch сбрасывают хвост; cadence после flush начинается
  заново. EOF требует точного confirmed endpoint. Coalescing + early flush при 500
  records удерживают размер batch ниже 1024-item store bound.
- Один serial control owner + in-flight guard. Четыре bindings, 16 intents; rejected
  Arm освобождает неиспользуемую регистрацию, сохраняя live/pending proposal.
- Recorder возвращает admission отдельно от commit receipts (batchID/revision).
  Не более трёх попыток head и capacity+1 heads за явный drain; без timer/background
  retry. Неудачный head остаётся в FIFO; следующий явный вызов может повторить.
  Это bound работы/памяти, не максимальной длительности outage. Default capacity8,
  clamp1…32, плюс один gap при overflow. Неустранимая ошибка сохраняет notice;
  legacy writer не включается. Overflow не превращает отвергнутый tail в heard time.
- Batch/item IDs и payload сохраняются на retry. Store transaction атомарен;
  unknown after-commit reply разрешается idempotent lookup того же batch без новой
  revision/interval/Qualification. Durable cursor принимается лишь по commit receipt;
  applied render может идти дальше. Before-commit fault не двигает durable SQLite.
- Optional mediaSHA256 в immutable History.Pass совместим с прежними hash-less
  snapshots. Новый adapter restore требует точного pass/media domain и читает SQLite
  frame/kind/revision; новый session/timeline + restartUnconfirmedTail gap. Нет authority
  playback JSON и достраивания до now. PreparedPass revalidates media before decoder replay.

## Проверено на конечной ревизии

Xcode27.3/27C47, Swift6 strict concurrency complete/warnings-as-errors. Synthetic
PCM/ALAC/FLAC/AAC fixtures, actual AVAudioEngine offline output и временные SQLite.
Никаких пользовательских audio fixtures, app install или физического listening.

- **20/20 policy cases**: 44.1/48/96kHz deadline внутри render block, границы pass
  на5s−1/5s/5s+1frame, ACK pause/seek/resume, stale/duplicate/missing delivery, muted,
  incoming muted prefix/repeated rejected Arm, шесть stale Arms затем успешный token8,
  capacity2+gap, source observation/output faults, before/after commit, restart.
  [Summary](../evidence/history-delivery/verification-summary.json),
  [primary report](../evidence/history-delivery/delivery-report.json),
  [frozen source hashes](../evidence/history-delivery/source-revision.json).
- Causal early-durable negative даёт expected exit1 с конкретной durability assertion;
  iOS26 Simulator typecheck exit0. Runner удалил собственный scratch.
- **Mac52/52**, history22/22, failures0/compiler warnings0:
  [command/exit](../evidence/history-delivery/macos.json), stdout/stderr рядом.
  **iOS Simulator history22/22**, failures/skips0, runtimeWarnings пуст, exit0:
  [command/exit](../evidence/history-delivery/ios.json),
  [xcresult summary](../evidence/history-delivery/ios-summary.json), tests tree рядом.
- Свежие **frame21cases/504renders/error0 + coordinate negative**, **command189cases/
  9groups/error0 + cancellation negative/TSAN1280000frames60000events loss0**, iOS26
  typecheck0: [regression summary](../evidence/history-delivery/regression-summary.json),
  primary в frame-regression/ и command-regression/. Engine C/PCM sources не менялись.
- Initial независимое ревью выявило два P2 (muted incoming rejection; rejected Arm
  registration leak). Оба воспроизведены actual render до исправления:
  [findings](../evidence/history-delivery/initial-review.json),
  [reproductions](../evidence/history-delivery/review-reproductions.json).
  Исправления и targeted regressions внесены; **fresh independent review закрыл оба,
  новых actionable findings нет**: [final review](../evidence/history-delivery/review.json).
  Reviewers читали код/diff/hashes/primary evidence, сами builds/tests/devices не запускали.

## Ресурсы, память и следующий этап

Собственные temporary integration/Mac/iOS/reproduction scratch удалены после экспорта
компактных результатов; raw xcresult/products не сохранены. Только свои outputs:
[disk accounting](../evidence/history-delivery/disk-cleanup.json). Общие кэши/runner/daemon,
чужой booted iPhone17 Simulator и медиа сохранены. Свой iPhone18Pro Simulator27.3
открыт для XCTest через device tools, после проверки закрыт/выключен. Нет своих
активных build/test/device sessions; оба reviewers завершены. Provider counter/остаток
100 turns неизвестны; не трактовать чат/compaction как сброс.
[Final manifest/checkpoint](../evidence/history-delivery/checkpoint.json) и полный patch
с untracked sources сохраняют текущую dirty рабочую папку; хеши не являются backup.

**Следующий отдельный gate: staged media deletion/fault injection.** Сначала сверить
текущие Store tombstones/Recorder и media lifecycle/leases/scan cancellation; точный scope
и критерии определить отдельно. Не включать production engine до нужных integration gates.
Realtime post-render ACK, safe retry/graph stop rejected commands, callback/deadline policy,
hardware routes/background/interruptions, быстрый seek, MP3, crossfade/EQ и physical
acceptance открыты. AX не возобновлять; подготовка к OpenAI OSS отложена. Wi-Fi/Mac/UI
идеи сохраняются в ROADMAP и не заменяют аудиооснову.
