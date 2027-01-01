# Staged media deletion / fault injection

2027-01-01, Europe/Moscow. **Gate завершён в сохранённом opt-in/offline scope.**
Реализация и final independent review сохранены без изменений. Production использует
прежний Playback. Lead завершил все четыре оставшиеся регрессии и verification contract.
Вход main/19e04d8, индекс пуст; 380/380 working, 21/21 probe, 10/10 review и 125/125
локальных evidence hashes совпали, reverse patch check exit0. [Входная копия](../evidence/media-deletion/final-regression-entry/verification.json).
Новых commits/push, device actions и доступа к пользовательской медиатеке не было.
Provider counter неизвестен; lead — единственный writer, новых подагентов не создавали.

## Scope и критерии

Новый opt-in control-side coordinator, реальные временные файлы/SQLite и offline render.
Не менять текущие MusicLibrary/PrototypeModel/Playback и не удалять пользовательские файлы.
Durable SQLite intent → cancel leases/scan/supply + confirmed ACK/drain → same-root
staging rename → history tombstone/rows purge → существующий settings.remove → unlink.
До полного завершения — pending/notice, стадии сохраняются для idempotent retry/restart.
Нет rollback, который восстанавливает уже tombstoned track или перезаписывает новые файлы.

Новые reader/preflight/seek операции получают bounded cancel permit; revoke блокирует
позднюю публикацию, rename/unlink ждут release всех readers. Один owner library root;
recovery до нового admission, finite очередь intent/leases и конечная работа за вызов.
Имя track — строго 64 lowercase hex, пути вычисляются локально; symlinks/conflicts
не ведут к удалению других assets. Незнакомые staging artifacts не удалять.

Проверки: active/prepared render fences, rejected ACK, pending terminal history I/O,
late PCM/History writes, scan/seek cancellation, injected faults/reopen после стадий, before/after
commit, rename/settings/unlink faults, legacy settings cleanup на iOS, migration v1→v2,
несвязанный track/файлы сохраняются. Только маленькие synthetic fixtures, owned scratch.
Нужны fresh history/frame/command regressions, Mac/iOS package checks и независимое ревью.

## Контрольная точка реализации

Добавлены MediaDeletionIntent, MediaReadPermit, StagedMediaDeletion и MediaDeletionTests.
HistoryStore schema2 содержит additive v1 migration и durable monotonic intent stages;
тот же commit объединяет tombstone/baseline/pass purge и historyDeleted. Контракт owner
явный: один coordinator/root, все новые reads/imports идут через его admission;
release только после закрытия readers и borrowed buffers. Production его не создаёт.
PassPCMReader/PreparedPass получили cancellable checks в bounded hash/decode/replay loops.

Coordinator ограничен32 pending intents/16leases и одним removal за раз. Stages:
requested→fenced→staged→historyDeleted→settingsRemoved→filesRemoved→complete.
CAS operation UUID/revision сохраняются при retry. History purge и historyDeleted
атомарны. Directory fsync после rename/unlink; completed guard хранится в SQLite.

## Проверено на конечной ревизии

Xcode27.3/27C47, Swift6 complete concurrency/warnings-as-errors. Tiny synthetic fixtures,
actual AVAudioEngine offline output и temporary SQLite; пользовательских audio нет.

- **Mac57/57** (UI43+Core14, History22/Deletion5), compiler warnings0.
  [Команда/exit](../evidence/media-deletion/macos.json), stdout/stderr рядом.
- **iOS Simulator27/27** (History22/Deletion5), failures/skips0/runtimeWarnings пуст.
  iPhone18Pro/iOS27.3; actual LibrarySettings.read/remove/write проверяет Listening,
  favorites/playlists/random order/lyrics offsets и несвязанные данные.
  [Команда/exit](../evidence/media-deletion/ios.json), [summary](../evidence/media-deletion/ios-summary.json).
- Deletion5 включает **28 before/after action/commit fault scenarios** с reopen/retry,
  lease revocation/retention, bounds, symlinks/conflicts/unknown staging и migration v1.
  Это injected faults/reopen; process termination и power loss не проверены.
- Конечный deletion probe **8/8**: current/prepared render deletion, rejected ACK и
  terminal-history I/O, late PCM/history, unrelated playback, fingerprint/preflight/seek/
  read/input cancellation. Barrier срабатывает после полезной работы (третий checkpoint).
  [Primary report](../evidence/media-deletion/deletion-report.json),
  [summary](../evidence/media-deletion/verification-summary.json),
  [source hashes21/21](../evidence/media-deletion/source-revision.json).
  Skip-fence negative exit1: deleted media still has live render supply; skip-input
  negative exit1: converter input check not reached; iOS26 typecheck exit0.
- Initial independent P2: next() мог вызывать много converter input reads до внешнего
  cancellation check при downsampling. PCMStream теперь проверяет permit перед каждым
  input read (≤2048source frames), сохраняет CancellationError; case44.1kHz→8kHz
  и causal negative проверяют отмену внутри repeated reads.
  **Fresh final review закрыл P2, новых actionable findings нет.**
  [Initial](../evidence/media-deletion/initial-review.json),
  [final review](../evidence/media-deletion/review.json), [frozen10/10](../evidence/media-deletion/review-source-revision.json).
  Reviewers читали code/diff/hashes/primary evidence, сами builds/tests/devices не запускали.

## Финальные регрессии и закрытие

После последней PCMStream/PassPCMReader правки **все четыре runner выполнены заново**,
последовательно из repo root. Ни исходники, ни tests/runners не менялись. Первичные
результаты прежних прогонов сохранены; они не подменяют эти final-source результаты.

| Runner / evidence directory | Фактический результат |
| --- | --- |
| history-final-regression | 20/20 policy cases; specific early-durable negative exit1; iOS26 typecheck0 |
| frame-final-regression | 21/21 cases, 504/504 seek renders, PCM error0; coordinate negative exit1; typecheck0 |
| command-final-regression | 189/189 cases, 9 groups, PCM error0; specific cancellation negative exit1; typecheck0; TSAN 1,280,000 frames/60,000 ordered events/loss0 |
| engine-final-regression | 6/6 mixed renders, 5/5 observations, PCM error0; specific gap negative exit1; same-format12/12; typecheck0; TSAN 1,280,000 frames/loss0 |

Команды из repo root:

~~~sh
python3 Verification/AudioFoundation/run_history_delivery_probe.py --evidence .agent/evidence/media-deletion/history-final-regression
python3 Verification/AudioFoundation/run_frame_mapping_probe.py --evidence .agent/evidence/media-deletion/frame-final-regression
python3 Verification/AudioFoundation/run_command_fence_probe.py --evidence .agent/evidence/media-deletion/command-final-regression
python3 Verification/AudioFoundation/run_engine_probe.py --evidence .agent/evidence/media-deletion/engine-final-regression
~~~

[Сводка primary exits/assertions/warnings/hashes](../evidence/media-deletion/final-regression-summary.json):
все expected exits совпали, compiler/TSAN warnings0, четыре specific negatives обнаружены.
Current-source manifests: history19/19, frame10/10, command14/14, engine7/7. Engine runner
сам manifest не создаёт: lead записал семь inputs до и сверил после unchanged runner.
Review10/10 и deletion-probe21/21 совпадают; retained Mac57/iOS27/deletion8 первичные
результаты проверены, повторять их без relevant изменений не потребовалось.

[MEDIA-DELETION.md](../../Verification/AudioFoundation/MEDIA-DELETION.md) завершён:
owner/admission, durable stages, fence/release ordering, retry/reopen, guards и границы.
Итоговые [checkpoint](../evidence/media-deletion/checkpoint.json),
[manifest](../evidence/media-deletion/final-working-tree.json) и
[полный binary patch с untracked](../evidence/media-deletion/final-working.patch) обновлены;
входной checkpoint/manifest/patch сохранён в final-regression-entry. Хеши не backup.

**Готовность:** ограниченный offline gate закрыт. Новую разработку автоматически не
начинать. Production lifecycle integration, realtime ACK/deadlines/rejected-command
retry/graph stop, hardware/background/interruptions, быстрый seek/MP3/crossfade/EQ и
physical acceptance остаются открытыми. Injected faults/reopen не доказывают process-kill
или power-loss recovery. Playback не переключён. AX не возобновлять; OpenAI OSS отложен.

## Ресурсы

Все четыре own scratch paths final runners отсутствуют; удалено только их содержимое
через TemporaryDirectory. Логи/JSON/source hashes сохранены, raw products не retained.
Шесть предыдущих scratch уже были удалены: [прежний учёт](../evidence/media-deletion/disk-cleanup.json).
Свежий учёт — final-regression-summary.json. Device tools не вызывались; чужой iPhone17,
долгоживущий xcodebuild/runner и общие caches/helpers/media сохранены. Новых собственных
build/test процессов после завершения нет. Физические установки прежние: [задача](iphone-install.md).
