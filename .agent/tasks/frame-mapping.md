# Engine adapter — fixed pass frames и seek/restore

Обновлено: 2027-01-01, Europe/Moscow. **Ограниченный offline этап завершён и прошёл ревью.**

Продолжение: [commands/cancellation fence](command-fence.md) также завершён offline.
В shared EngineAdapterProbe расширен только conditional main; свежая regression504/504
с PCMerror0 сохранена в command-fence/frame-regression. Frame reader/domain источники прежние.

## Вход и границы

Пользователь попросил систему аудиокадров, точную длительность, seek/restore mapping;
сохранить рабочую папку/FPS helpers и беречь диск Mac. Старт: main,
HEAD19e04d8f2256197480daa0d79e9ec45bb1736585, Git clean; HEAD не менялся.
Старый transfer HEAD исторический после публикации. Совпали132/132publication source hashes
и7/7engine hashes; из85старых snapshot файлов82прежние, README/IDEAS-REVIEW/FPS helper
изменены до старта и уже опубликованы. [Вход](../evidence/frame-mapping/startup.json).
Финальная сверка и новая рабочая версия: [checkpoint](../evidence/frame-mapping/checkpoint.json),
[manifest](../evidence/frame-mapping/final-working-tree.json). Старый snapshot85 сохранён.

## Реализация и решение

[Контракт](../../Verification/AudioFoundation/FRAME-MAPPING.md): passID + SHA256 media +
фиксированная целая PCM rate + фактический normalized frameCount после полного EOF drain.
Точная длительность — frameCount/rate, terminal position==frameCount. Metadata seconds
и route rate не заменяют координаты. До окончания preflight pass не готов; пустой decode
отклоняется. Counting/discard блоками997, hash64KiB, полного PCM cache в adapter нет.
Seek/restore заново декодирует от начала, пропускает ровно canonical prefix и передаёт
offset первого блока. Это correctness reference с O(position) cost, не финальная latency
политика длинных файлов. decodedPosition — supply, не heard position.
Codable хранит целый кадр и валидирует domain/границы. Restore повторяет preflight, сверяет
media digest/count/rate, сохраняет passID. Asset immutability зависит от будущего control
owner/file lease; hash не защищает от изменения in-place во время активного reader.

Новые PassFrameDomain/PassCheckpoint/PassPCMReader + FrameMappingProbe/runner и документ.
EngineAdapterProbe получил только conditional @main для reuse fixture/harness;
ENGINE-ADAPTER и публичный VERIFICATION обновлены. App/History/Transport source не менялся.
History.swift компилируется в probe для реального union/qualification reducer.
Source/doc freeze8files, compiled revision10files. [Полный implementation patch](../evidence/frame-mapping/implementation.patch),
[review input](../evidence/frame-mapping/review-input.json), [revision](../evidence/frame-mapping/source-revision.json).

## Выполненные проверки

Команда: python3 Verification/AudioFoundation/run_frame_mapping_probe.py.
Xcode27.3/27C47, Swift6.4.4, language6/strict concurrency complete/warnings-as-errors;
C11/Wall/Wextra/Werror. Все compile/typecheck/positive-run stderr пусты.
[Summary с командами/exit](../evidence/frame-mapping/verification-summary.json),
[primary report](../evidence/frame-mapping/frame-mapping-report.json).

- 21codec/rate cases: PCM/ALAC/FLAC/AAC, mono/stereo, pass44.1/48/96kHz.
  12positions ×2chunks509/1024 ×21 = **504/504** seek/JSON restore/actual offline renders;
  maxPCMerror0, точные sourceStart и EOF/no-credit tail. Каждый graph открывает output tick0,
  сохраняя абсолютный pass frame. Это reset mapping, не настоящий hardware route change.
- Rate planning floor/ceil проверен независимым small-integer oracle; large full-width
  arithmetic/overflow, Int64 JSON>2^53, invalid domain/frame, clamped seconds/NaN/Inf.
- Confirmed spans подаются существующему History reducer: точный порогceil75%, skipped
  prefix не учитывается; discontiguous ranges/relisten/JSON progress restore не добавляют
  coverage и повторный зачёт. Нет Recorder/SQLite delivery.
- Same-length PCM payload replacement отклоняется; неизменённый файл после перемещения
  совместим. Missing/empty files и изменённые rate/duration/pass identity отклоняются.
- Coordinate-only negative даёт expected exit1 именно confirmed pass coordinate mismatch;
  PCM не меняется. iOS26Simulator typecheck exit0; исполнения probe на iOS нет.

Прежний runner повторён с --evidence .agent/evidence/frame-mapping/engine-regression:
6/6mixed chains/error0,5/5fault cases, TSAN1280000frames/diagnostics0,
same-format12/12 и iOS26typecheck0. [Summary](../evidence/frame-mapping/engine-regression/verification-summary.json).
Sample-only delay7frames по-прежнему падает именно на PCM mismatch.
App/UI tests/build не запускались: app source неизменен; production не включён.

## Независимое ревью и ограничения

Один fresh native reviewer с явными .codex/agents/klang_reviewer.toml instructions:
**существенных P1/P2 нет**. Проверил полный diff, code, primary outputs и8+10hashes;
свои builds/tests/devices не запускал и файлы не писал. [Вердикт](../evidence/frame-mapping/review.json).
После freeze source/doc правок нет. Роль lead — integration/testing/memory; клонирования,
параллельного writer или shared-device работы не было. Новых findings нет; экономия
времени/стоимости делегирования не измерялась. Нормализованный oracle разделяет converter
с adapter, поэтому не является независимым SRC-quality oracle; native payload check отдельный.
MP3 untested: system encoder не создал fixture. Большие/повреждённые файлы, scan cancellation,
реальные routes/realtime/latency и физический iPhone остаются gates.

## Сохранность, ресурсы и следующий шаг

Все132app publication source hashes и внешние FPS helper hashes совпали; SHA не backup.
Изменения сохранены в текущем checkout без commit/push/reset/clean/stash/install/uninstall.
Пользовательская музыка не читалась/не копировалась/не менялась. Свои compiler scratch
350823247logicalbytes (≈335MiB) удалены, свои fixtures также удалены;
[точный учёт](../evidence/frame-mapping/disk-cleanup.json). Общие кэши/runner/устройства не трогались.
Своих активных проверок/подагентов нет. Provider counter/остаток100turns неизвестны.
Ordered command/cancellation fence завершён в отдельном этапе выше; далее
реальная HistoryRecorder/SQLite/cadence доставка и staged media deletion. Production
activation, crossfade/EQ и physical acceptance позже; AX автоматически не возобновлять.
