# Hosted realtime adapter — ограниченный gate завершён

2027-01-01, Europe/Moscow. **Реализация, проверки и fresh independent review завершены.**
Пользователь разрешил изолированный realtime-адаптер; production не переключать,
прежние changes и медиатеку сохранить. Lead — единственный writer; researcher и два
последовательных read-only reviewer завершены. Provider counter/остаток100turns неизвестны.

## Вход и сохранность

main, HEAD19e04d8f2256197480daa0d79e9ec45bb1736585; индекс пуст, commit/push нет.
Вход381/381 source hashes и3checkpoint hashes совпал с завершённым media-deletion gate:
[сверка](../evidence/realtime-adapter/entry-verification.json). Input manifest/полный patch
сохранены в evidence/realtime-adapter/input-final-working-tree.json и input-final-working.patch.
Новые executable файлы только в Verification/AudioFoundation; все прежние source/tests/
runners, package code, Xcode project и FPS helpers прежние. Обновлены пять doc/memory файлов.
User media не читали/не копировали/не меняли. Reset/clean/stash/uninstall нет.

## Реализация и контракт

[REALTIME-ADAPTER.md](../../Verification/AudioFoundation/REALTIME-ADAPTER.md) — подробный контракт.
RealtimeRenderBridge: cached engine call → validate full status/bytes/source coverage →
atomic whole receipt,8slots×256events; прежний Fence bridge:4PCMslots/16commands/256events.
Callback1...1024frames (tested257), bridge219160bytes. Нет Swift/actor/file/SQLite/alloc/wait
в callback. RealtimeEngineHost содержит setup/stop ObjC и C block invocation без ARC на RT.
Actual AVAudioEngine работает в manual .realtime; hardware/AVAudioSession не открывается.

Source events — candidates до успешного полного output. Hidden source fault, partial/error,
coverage/time/receipt failure закрывают epoch, failed output обнуляется. Confirmation —
engine output, возвращённый host callback; не hardware delivery/audibility. Host clock не
приравнивается к engine frame0; hardware deadline translation остаётся следующим gate.
Serial MainActor numeric owner: один logical intent (остальные Busy), matched epoch/
sequence/fence/token/generation ACK, <=3attempts, <=1retry и8receipts/service. Known Late/
unpublished Full допускают bounded explicit retry; unknown ACK timeout не переигрывается.
Stale/Conflict/Obsolete → stop/resync. Boundary/current commit по confirmed render order.

Единый atomic stop/active gate; quiescence до engine.stop, no RT waiting. Host detach/join
обязателен перед destroy. Reset создаёт новый engine/epoch с explicit confirmed source
checkpoint; старый bridge не переоткрывается. Production queue/history/media integration
пока не включена, legacy writers не менялись.

## Final primary verification

[Сводка54primary exits/hashes/8specific negatives](../evidence/realtime-adapter/verification-summary.json).
Xcode27.3/27C47, Swift6 complete concurrency/warnings-as-errors; source hashes совпали.

- [probe-verified](../evidence/realtime-adapter/probe-verified/verification-summary.json):
  **18/18 expected statuses**, **10policy groups**, **6codec/rate fixtures в одном графе**,
  PCMerror0; C/ObjC/Swift host и C hostile engine под TSAN, diagnostics0.
- C7groups/7failed-output modes/3boundary fences,10000callbacks/640000frames/
  30000ordered events/loss0. Held callback не публикует receipt; arrival-after-admission,
  in-flight stop и concurrent callback rejection проверены. Старый source/error/coverage
  failure не выдаётся за successful output; неполные metadata/pointers восстанавливаются.
- Actual realtime: pause/seek/resume, before/at/after incoming boundary, Late retry,
  finite Full retry→actual stop, unknown ACK timeout, starvation, receipt/source failure,
  overlapping intent Busy, repeated Resume и reset с confirmed checkpoint.
- Specific false-confirmation и partial-cleanup negatives exit1 с нужными assertions.
  iOS26 Simulator C/ObjC compile и Swift typecheck exit0. Это не iOS execution.
- Пять свежих regressions: **history20**, **frame21/504**, **command189/9+TSAN**,
  **engine6/5+TSAN/same-format12**, **deletion8+два negatives**. Все expected exits,
  specific assertions/typechecks прошли, PCMerror0; manifests19/10/14/7/21 совпадают.
  Последний fix менял только новые RT files, их inputs не затронуты. Package source
  прежние; Mac57/iOS27 из deletion gate здесь не повторяли и не выдаём за новый run.

Команда из repo root:

~~~sh
python3 Verification/AudioFoundation/run_realtime_adapter_probe.py
~~~

Runner сохраняет primary records/source hashes и удаляет только свой TemporaryDirectory.
Baseline commands — прежние run_history_delivery/frame_mapping/command_fence/engine/
media_deletion_probe.py, evidence направлены в одноимённые *-regression directories.

## Independent review и исправление

Researcher проверил installed SDK headers, realtime block/timestamps/stop/retry contract;
своих tests/builds/devices/edits не делал: [результат](../evidence/realtime-adapter/research.json).
Initial reviewer12/12review+21/21probe hashes нашёл один P2: partial mDataByteSize shrink
оставляет lastSample0.25 при status-50/silence=true. Lead [воспроизвёл](../evidence/realtime-adapter/partial-output-reproduction.json).
Fix сохраняет исходные host buffers, отвергает pointer replacement и очищает весь requested
range; regression несёт ненулевой хвост. [После fix](../evidence/realtime-adapter/partial-output-fixed-check.json)
lastSample0, а отдельный causal negative возвращает прежний defect и обнаруживается.
Guard nonfinite setup rates и hostile metadata case также проверены.

**Fresh final independent review: P2 закрыт, новых material findings нет.**
[Final report](../evidence/realtime-adapter/review.json), [frozen12/12](../evidence/realtime-adapter/review-source-revision.json).
Reviewer сверил final21/21probe и все regression manifests, primary exits/logs/reports,
381input hashes; свои tests/builds/devices/edits не делал. Код после review не менялся.

## Итог, ресурсы и дальнейшая граница

[Checkpoint](../evidence/realtime-adapter/checkpoint.json), [manifest](../evidence/realtime-adapter/final-working-tree.json),
[полный binary patch с untracked](../evidence/realtime-adapter/final-working.patch).
Нужна текущая dirty папка; хеши не backup. Gate готов только в описанном hosted scope.
Full PlayQueue/Playback/SQLite/media lifecycle, hardware output/clocks/deadlines/routes/
background/interruptions, MP3/fast seek/crossfade/EQ/UI/physical acceptance ещё открыты.
Не начинать следующий gate автоматически. Production прежний; AX/OpenAI отложены.

13recorded own scratch paths отсутствуют; compact logs/JSON/hashes и reproduction сохранены:
[учёт](../evidence/realtime-adapter/disk-cleanup.json). Device sessions не открывали,
app не ставили; чужой long-running xcodebuild/runner/симулятор, caches/helpers/media сохранены.

## Передача по запросу пользователя

2027-01-01 память и полный [checkpoint передачи](../evidence/session-transfer-realtime/checkpoint.json)
подготовлены по .agent/TRANSFER.md. Входные 394 working/446 evidence hashes, три SHA checkpoint,
review и все source manifests совпали; исходный checkpoint gate сохранён без изменений.
При передаче менялись только STATE и две записи задач; новых builds/tests/devices нет.
[Продолжение и предлагаемый следующий gate](session-transfer.md#ближайшее-действие-нового-чата).
