# Engine adapter — ordered commands/cancellation fence

Обновлено: 2027-01-01, Europe/Moscow. **Ограниченный offline этап завершён; initial P2 закрыт fresh final review.**

## Вход и scope

Пользователь поручил следующий ограниченный этап commands/cancellation на границе треков,
сохранять рабочие изменения/FPS helpers и беречь диск. main,
HEAD19e04d8f2256197480daa0d79e9ec45bb1736585;205/205хешей предыдущего frame-mapping
checkpoint совпали, все14входных dirty paths сохранены. [Вход](../evidence/command-fence/startup.json).
Lead — один writer, затем независимый reviewer; app/Transport/History и FPS files не меняются.

## Контракт и реализация

[COMMAND-FENCE](../../Verification/AudioFoundation/COMMAND-FENCE.md): новый отдельный C bridge,
4PCMslots×1024stereo,16outstandingcommands включая future pending,256candidateevents.
Control один producer, render один consumer; reverse event ring. Render хранит generation,
active/incoming token; commands сортируются по effective output frame и sequence. Перед
first positive incoming frame применяются все команды этого fence. Invalidate продвигает
generation/закрывает supply и отбрасывает старые/partial queued slots; token cancel после
boundary obsolete. Ack/boundary/source spans принимаются только после успешного output.
Callback-entry command snapshot задаёт admission: поздние commands явно Late, не success.
Future command не скрывает более ранний urgent fence; total capacity не обходится pending queue.
Overflow закрывает epoch без продвижения owner; rejected/full публикация не означает applied.
В production нужны безопасный retry/graph stop и realtime post-render acknowledgement.

Новые C bridge/header/stress tests, Swift offline harness/control helper/probe, runner/doc.
EngineAdapterProbe получил ещё один conditional main; прежние reducers/readers неизменны.
Control helper действительно использует TransportTransition: commits boundary до следующей
семантической команды и сохраняет новый queue edit при delayed UI/duplicate receipts.
Реальные PlayQueue policy/command bodies, календарный sleep и production не подключаются.

## Выполненные проверки текущей ревизии

Команда: python3 Verification/AudioFoundation/run_command_fence_probe.py.
189/189cases/PCMerror0:63constant boundary cases +126decoded mixed fixture cases.
9policy groups: future/urgent ordering, cancellation/replacement/stale tokens, zero gain
vs content silence, rejected Arm cleanup, late/obsolete/duplicate/old-epoch/UI delivery,
same/later-fence generation resume, repeated Resume before/at/after boundary,
total outstanding bound/retry и overflow/source error.
Negative bridge пропускает Invalidate и падает именно на cancellation PCM mismatch.
TSAN20000blocks/1280000frames/60000orderedACK-boundary-span events/loss0; diagnostics0.
Это concurrent ARM/SPSC integrity test, не realtime latency/concurrent cancellation benchmark.
iOS26Simulator typecheck0; исполнения probe на iOS/телефоне нет. Swift6/strict concurrency
complete/warnings-as-errors; C11/Wall/Wextra/Werror. Positive/compile/typecheck/TSAN stderr пусты.
[Primary summary с командами/exit](../evidence/command-fence/verification-summary.json),
[report](../evidence/command-fence/command-report.json), [14source hashes](../evidence/command-fence/source-revision.json).

Fresh regressions с --evidence .agent/evidence/command-fence/frame-regression и engine-regression:
[frame](../evidence/command-fence/frame-regression/verification-summary.json)21cases/504renders/error0,
coordinate negative detected; [engine](../evidence/command-fence/engine-regression/verification-summary.json)
6/6mixed/error0,5/5faults,TSAN1280000frames,same-format12/12,specific PCM negative detected.
Оба iOS26typecheck0. App/UI build/test не запускались: их sources прежние, production не включён.

Первое independent review нашло concrete P2: repeated Resume before/at boundary вызывал
transport.replace и удалял proposal, в то время как C сохранял incoming token.
Новый тест на старом helper действительно упал с repeated resume cancelled pending transition.
[Initial review/reproduction](../evidence/command-fence/initial-review/review.json),
[primary failure](../evidence/command-fence/resume-reproduction/command-fence.json).
Исправлено: already-playing Resume идемпотентен, план сохраняется; добавлены real PCM/current/
queue и следующая Invalidate checks для frames72/73/74 при boundary73. Весь runner повторён
на исправленной ревизии:189cases/error0,9policy groups, negative/TSAN/iOS typecheck зелёные.
Fresh independent review подтвердило закрытие P2, новых существенных P1/P2 нет;
[final verdict](../evidence/command-fence/review.json). Root source14/freeze9хешей и Source10хешей
frame regression также прежние; повтор unchanged regressions после helper-only fix не нужен.
Fixed snapshot9files: [freeze](../evidence/command-fence/review-input.json),
[полный exact-stage patch](../evidence/command-fence/implementation.patch); shared files
в patch сверены с baseline hashes предыдущего frame этапа. Initial revision/patch/logs
сохранены в initial-review; root evidence уже соответствуют исправленной ревизии.
Своих активных build/test процессов/подагентов нет. Свои каталоги всех6запусков, включая expected failure, удалены;
[точный учёт](../evidence/command-fence/disk-cleanup.json). Измерено549137020logicalbytes
(≈524MiB); объём expected-failure scratch до удаления не измерен, он в сумму не включён.

Своих устройств не использовано; только локальные synthetic fixtures без audio device.
Provider counter/остаток100turns неизвестны. Реальные routes/background/realtime/History
delivery/staged deletion, physical acceptance, MP3/crossfade/EQ и AX вне этого этапа.

## Итог, сохранность и следующий шаг

Два независимых read-only reviewer с явными klang_reviewer.toml instructions: первый нашёл
реальный P2, fresh final reviewer проверил исправление. Они не писали файлы, не запускали
builds/tests/devices/children. Количественная экономия делегирования не измерялась.
После final freeze source/doc изменений нет; обновлены только публичный verification index
и память. [Final checkpoint](../evidence/command-fence/checkpoint.json),
[текущий manifest](../evidence/command-fence/final-working-tree.json),
[полный working patch](../evidence/command-fence/final-working.patch).
Все132publication app source и оба внешних FPS helper hashes прежние. Предыдущая dirty
frame работа сохранена; EngineAdapterProbe меняет только conditional main, ENGINE-ADAPTER
дополнен ссылкой на новый gate. Остальные source frame/transport/history не менялись.
HEAD прежний, commit/push/reset/clean/stash/install/uninstall нет. Пользовательская музыка
не читалась/не копировалась/не менялась; shared runner/cache/device не трогались.
Следующий bounded gate — доставка подтверждённых spans в HistoryRecorder/SQLite с sample
cadence/retry/durable checkpoint adoption; staged media deletion позже. Realtime post-render
ACK, safe retry/graph stop on rejection, hardware callback/deadline policy, реальные routes,
scan cancellation/leases и physical acceptance остаются production gates. AX не возобновлять.
