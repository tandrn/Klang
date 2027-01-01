# Engine adapter — mixed codecs и наблюдение рендера

Обновлено: 2027-01-01, Europe/Moscow. **Offline probe завершён и прошёл ревью; подготовлена передача новому чату.**

## Вход и результат

Запрос: подготовить mixed-format/codec и наблюдение реального рендера; беречь диск.
main, HEAD fcb574f45ec5c7880e3429ce10b78ae700f0dae7, индекс пуст. При входе совпали все76
сохранённых SHA-256 и отдельно24stage-one/4transport/5history.
[Вход](../evidence/engine-adapter/input-working-tree.json), [startup](../evidence/engine-adapter/startup.json).

Добавлены7verification файлов вне app targets: EngineAdapterProbe.swift, PCMStream.swift,
RenderProbeBridge.c/.h, RenderProbeBridgeTests.c, run_engine_probe.py и ENGINE-ADAPTER.md.
[Ревизия](../evidence/engine-adapter/source-revision.json),
[полный patch](../evidence/engine-adapter/implementation.patch),
[контракт и открытые gates](../../Verification/AudioFoundation/ENGINE-ADAPTER.md).
AVAudioFile → streaming AVAudioConverter → fixed PCM slots/C SPSC → AVAudioSourceNode
→ offline output. Codec/file I/O вне callback, без новых dependencies или app source правок.

## Что проверено

- Xcode27.3/27C47, Swift6.4.4, language mode6, strict concurrency complete и warnings-as-errors;
  C11, Wall/Wextra/Werror. Все compile/typecheck stderr пусты.
- **6/6 mixed chains**: output44.1/48/96kHz × decode chunks509/1024, oracle997,
  output quantum257. PCM44mono/96stereo, ALAC48stereo, FLAC44stereo, AAC/M4A44mono/48stereo.
  Output vs decoded PCM oracle: maxerror **0**. Native oracle отдельно сверяет source payload
  и длину; lossless max5.96e-8; AAC max0.0392/rms0.00240. SRC duration rounding≤1frame/file.
- **5/5 observation checks**: starvation257frames без source advance; positive-gain content
  silence против gain0; sticky overflow с первым losttick257; oversized output failure;
  source failure после выдачи candidates. Engine вернул success/status0 при source error:
  одного output success недостаточно, source error counter теперь запрещает promotion.
- Пятисекундный sample deadline и first positive incoming frame проверены по actual offline
  spans. Это calculation oracle, не durable cadence HistoryRecorder/SQLite/background.
- C FIFO stress **20000blocks /1280000frames** под ThreadSanitizer: diagnostics0,
  PCM целы и упорядочены, observation loss при overflow явная. Не latency/soak benchmark.
- Same-format regression **12/12**, maxerror0. Sample-only delay7frames при сохранённых
  token/cursor/duration дал expected exit1 именно на **sample mismatch0.2719279**;
  runner требует эту конкретную категорию ошибки.
- iOS26 simulator **typecheck exit0**, исполнения на iOS/устройстве нет.
  [Primary summary/команды](../evidence/engine-adapter/verification-summary.json),
  [render report](../evidence/engine-adapter/render-report.json); primary logs рядом.
- **MP3 decoder не проверен**: system encoder не создал fixture
  (com.apple.coreaudio.avfaudio:1718449215). Это не отсутствие MP3 decoder. Нет ADTS AAC,
  WAV/AIFF container matrix, arbitrary channel layouts, больших/повреждённых файлов.

## Ревью и исправления

Первый reviewer нашёл один P2: negative control вставлял invalid token999, падал на
проверке token раньше PCM comparison; runner принимал generic assertion.
[Finding](../evidence/engine-adapter/initial-review-findings.json), initial-source-revision/
initial-implementation.patch и initial-negative-gap.stderr.log сохранены рядом.
Исправлено sample-only seven-frame carry delay с валидной атрибуцией и точным failure check.
Повторён весь runner на final revision, все проверки выше относятся к нему.
Свежий независимый final reviewer подтвердил: **P2 закрыт, новых существенных P1/P2 нет**.
[Финальный вердикт](../evidence/engine-adapter/review.json). Сверены все7SHA-256, patch,
HEAD и сохранность74входных хешей плюс2external deltas. После ревью source не менялся.
Оба reviewer получили явные role instructions; выполняли только read/hash/inspection,
без собственных builds/tests/devices. Реальная польза ревью: найден и исправлен неверный
negative control; время/стоимость делегирования не измерялись.
Normalized PCM oracle использует тот же PCMStream/AVAudioConverter с другим разбиением;
это проверка передачи/стыковки PCM, не независимое доказательство качества SRC.
Native payload/duration oracle отдельно сверяет результат с созданным оригиналом.

## Сохранность и ресурсы

Во время этапа извне изменены ModernLibrary.swift и Verification/prepare_phone_tests.py
(mtime2027-01-01 00:24:25+0300); lead их не писал. **74/76** входных хеша прежние,
две внешние версии сохранены на месте. [External hashes](../evidence/engine-adapter/external-changes.json),
[их текущий diff](../evidence/engine-adapter/external-current.patch).
Источники history/transport не менялись. Старые app/UI тесты не проверяют внешние UI правки.
Hash не backup; нужен текущий dirty checkout. Commit/push/reset/clean/stash/uninstall нет.
Медиа не читались/не копировались/не менялись. Lead владеет engine scope, shared device не использован.

Runner использует TemporaryDirectory и удаляет только свои outputs после экспорта logs.
Final scratch154576625 logical bytes удалён, initial154577105 тоже; debug binary/object286352bytes
удалены. [Учёт](../evidence/engine-adapter/disk-cleanup.json), primary summary подтверждает
final scratch_removed=true. Точный free_bytes_at_final_check сохранён в итоговом checkpoint;
общий free space зависит и от сторонней активности. Чужой AgentDeviceRunnerPID38150/симуляторы/кэши не трогать.
Provider counter/остаток100turns неизвестны; новые сессии/модели для обхода не создавались.

## Следующий ограниченный этап

Этот offline milestone завершён; [итоговый checkpoint](../evidence/engine-adapter/checkpoint.json)
и [snapshot85файлов](../evidence/current-working-tree.json) сохраняют исходники и evidence.
Постоянный pass frame domain, точная длительность и seek/restore mapping впоследствии
реализованы и проверены в [отдельном offline этапе](frame-mapping.md). Его текущая версия
предшествует production integration, использует eager preflight/replay и прошла review.
[Cancellation/command generation fence](command-fence.md) впоследствии также завершён
offline с final independent review. Далее реальная доставка HistoryRecorder/SQLite/cadence
и staged media removal с fault injection; production/realtime integration остаётся gate.
Realtime postrender/latency, shared timeline/decks, background/routes/interruptions и физический
iPhone остаются gates. Production Playback активировать после них; crossfade/EQ отдельно.

## Передача 2027-01-01

По запросу пользователя выполнен TRANSFER.md; новая разработка здесь не начинается.
[Запись передачи](session-transfer.md), [transfer checkpoint](../evidence/transfer-checkpoint.json).
Все83файла последнего checkpoint повторно совпали; дополнительно извне появились
Verification/LabFrameProbe.swift и Verification/summarize_phone_fps.py. Они сохранены,
не принадлежат engine scope, их наличие не означает проверку FPS или физического телефона.
Текущий snapshot содержит85файлов; 7engine source hashes и весь patch прежние.
Primary logs/summary/review/patch сохранены; своих процессов, подагентов и устройств нет.
Общий runnerPID38150 не трогался. При передаче builds/tests не повторялись.
Удалённые временные бинарники, fixture audio и caches из evidence полностью не восстановить;
для новых диагностик запустить runner заново. Нужен этот dirty checkout; hash не backup.
