# PlayQueue + realtime transport — изолированный gate

2027-01-01, Europe/Moscow. Пользователь поручил начать изолированную интеграцию с
реальными PlayQueue/transport reducer, без production activation и изменений медиатеки.
**Ограниченный hosted gate завершён: реализация, проверки и fresh final review.**
Lead — единственный writer. Read-only
researcher завершил проверку семантики; builds/tests/devices не запускал.

## Вход и контракт

- main, HEAD19e04d8f2256197480daa0d79e9ec45bb1736585; индекс пуст, commit/push нет.
  Startup сверил394/394working и452/452evidence,3SHA и все source manifests передачи.
  [Entry checkpoint](../evidence/queue-transport/entry-checkpoint.json),
  [input manifest394files](../evidence/queue-transport/input-working-tree.json),
  [полный input patch с untracked](../evidence/queue-transport/input-working.patch).
- Новые executable файлы только Verification/AudioFoundation. Production/package
  sources и текущая Playback не меняются; пользовательскую медиатеку не открываем.
- RealtimeQueueOwner владеет полной копией PlayQueue и настоящим TransportTransition.
  Numeric owner передаёт typed confirmations только после проверки целого receipt;
  semantic copy и numeric copy публикуются синхронно после проверки всей пачки.
  Edits применяются в момент matching ACK к тогдашнему current, не к старому snapshot.
- Actual PlayQueue/Loop/CollectionFilter cases и overload извлекаются из production
  source без изменения алгоритма/metadata. Track.id, AlbumID и поля settings — явно
  отмеченные dependency shells. Это не проверка полной iOS модели/приложения.
- Один pending intent; overlapping Busy без оптимистической мутации. Edit/seek
  используют Invalidate, после ACK renderer paused до refill + explicit Resume.
  Resume перед новой подготовкой paused manual transition; repeated Resume сохраняет
  уже armed plan. Numeric pass tokens монотонны, в том числе после cancellation.
- Sleep end: suppress automatic + explicit known EOF pause. Sleep deadline: настоящий
  output-frame pause fence, резервируется при удержанном host; arm ACK обслуживается
  до его публикации. Пока deadline pending, конкурирующие запросы Busy. Horizon<=24h;
  ACK timeout учитывает remaining output duration+1s; Late → stop без replay deadline.
  Full/unpublished deadline теперь синхронно закрывает admission, без retiming retry.
  Это консервативный hosted contract, не интерактивный production sleep timer.

## Проверки и ближайшее действие

- Initial primary прошёл17policy groups/6codec fixtures/PCMerror0 под TSAN. Negative
  early-commit обнаружен; missing-invalidation сначала падал на semantic state assertion
  раньше PCM assertion. Проверка PCM перенесена первой для specific causal detection.
- Вторая проверка probe-verified passed; затем numeric owner закрыт как private,
  добавлен delayed next и настоящее advance(.next/.previous) с invalidation старого
  auto proposal до выбора от confirmed current после Resume ACK.
- [Primary18groups/6fixtures](../evidence/queue-transport/probe-manual/verification-summary.json):
  PCM обоих channels error0, TSAN clean, оба specific negatives и iOS26 typecheck passed.
- [Fresh realtime regression](../evidence/queue-transport/realtime-regression/verification-summary.json):
  10groups/6fixtures/error0, C7groups/7failure modes/3boundaries,640000frames/30000events/
  loss0 под TSAN, оба negatives и iOS26 C/ObjC compile/typecheck passed.
  Пять predecessor source manifests19/10/14/7/21 совпали; эти gates не повторяли.
- [Initial independent review](../evidence/queue-transport/review-initial.json) подтвердил
  P2: unconditional sleep=.off при Resume теряет pending endOfTrack; новых material
  findings нет. Lead [воспроизвёл actual test](../evidence/queue-transport/review-p2-reproduction/queue-transport-tsan.stderr.log):
  edit→ACK→Resume падает specific assertion. Исправлено: endOfTrack живёт до explicit
  disable/confirmed EOF, выполненный deadline снимается отдельно. Добавлены тесты
  edit/pause/seek→Resume, one-shot completion и hostile Full deadline fail-closed.
- probe-reviewed после fix passed20groups/6fixtures/error0. Финальный
  [probe-accepted](../evidence/queue-transport/probe-accepted/verification-summary.json):
  **14/14expected exits**,20groups/6fixtures/error0 обоих channels, TSAN clean,
  три specific negatives (early queue/stale PCM/original sleep P2), iOS26typecheck0.
- [Final realtime regression](../evidence/queue-transport/realtime-regression-final/verification-summary.json):
  **18/18expected exits**,10groups/6fixtures/error0, C640000frames/30000events/loss0
  под TSAN, оба negatives+iOS C/ObjC compile/typecheck.
  [Audit](../evidence/queue-transport/verification-audit.json):24/24queue+21/21RT hashes,
  frozen10/10,32expected statuses,5specific negatives, diagnostics чистые.
- **Fresh final independent review: P2 закрыт, новых material findings нет.**
  [Final report](../evidence/queue-transport/review.json) сверил10/10frozen+24/24queue+21/21RT,
  5/5extraction hashes и все expected exits/negatives. Код после freeze не менялся.
  Reviewer builds/tests/devices не запускал. Researcher/оба reviewers completed.
- [Combined summary](../evidence/queue-transport/verification-summary.json),
  [final checkpoint](../evidence/queue-transport/checkpoint.json),
  [manifest](../evidence/queue-transport/final-working-tree.json),
  [полный patch с untracked](../evidence/queue-transport/final-working.patch).
  Initial review подтвердил реальный sleep P2; coordination без write conflicts,
  измерений экономии времени/стоимости нет.

## Границы и ресурсы

SQLite history/media lifecycle, hardware delivery/clocks/deadlines/routes/background/
interruptions, MP3/fast seek/crossfade/EQ/UI/physical acceptance не входят в этот gate.
Production остаётся на Playback. AX и подготовка OpenAI отложены.
Своих device sessions/установок нет. Чужой xcodebuild PID38150/PPID242 сохранён.
Все новые builds завершены;9owned scratch paths отсутствуют, compact evidence сохранены.
Shared caches/helpers/media не трогали; текущая dirty папка обязательна, hashes не backup.
Provider counter/остаток100turns неизвестны.

## Передача по запросу пользователя

2027-01-01 подготовлена [передача](session-transfer.md) по TRANSFER.md.
Вход399working/399gate evidence/3SHA+10review+24queue+21RT и все predecessor manifests
совпали; исходный checkpoint gate сохранён. При передаче меняются только STATE и
две записи задач, без code/builds/tests/devices. Следующий decoder/refill gate
предложен, но ещё не поручен и не начат.
