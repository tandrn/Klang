# Историческая передача: history / SQLite / media lifecycle

Актуальное состояние после работы другого чата и продолжения Lab —
[device-output-integration](device-output-integration.md) и [STATE](../STATE.md).
Ниже сохранён checkpoint прежней ревизии; он не заменяет текущие файлы.

2027-01-01, Europe/Moscow. Пользователь поручил изолированный lifecycle этап после
decoder/refill, затем подготовку передачи по [TRANSFER.md](../TRANSFER.md). Этап завершён,
проверен и принят свежим независимым ревью. Production остаётся на прежнем Playback.
После итогового ответа старый чат прекращает изменения; следующий чат принимает роль
единственного writer после сверки. Следующий инженерный этап не начат и отдельно не поручен.

## Точная рабочая версия

Репозиторий: /Users/danielzanyshov/Desktop/ipod_project/WheelPrototype.
Ветка main, HEAD `19e04d8f2256197480daa0d79e9ec45bb1736585`; индекс пуст, commit/push нет.
[Checkpoint передачи](../evidence/session-transfer-lifecycle/checkpoint.json),
[manifest 410 файлов](../evidence/session-transfer-lifecycle/final-working-tree.json),
[полный binary patch с untracked](../evidence/session-transfer-lifecycle/final-working.patch),
[итоговая целостность](../evidence/session-transfer-lifecycle/final-integrity.json).
Нужна текущая dirty рабочая папка; чистый clone или другой worktree её не заменяет.
На другой машине нужны также untracked и local evidence. Хеши не заменяют backup;
подготовка передачи сама не копирует файлы на другую машину.

[Входная сверка](../evidence/session-transfer-lifecycle/entry-verification.json):
410/410 working files, 481/481 записей lifecycle evidence manifest, все SHA checkpoint,
10/10 frozen sources, по 170/170 sources каждого из трёх iOS runs, history19/queue24/RT21
и 282/282 исходных decoder evidence совпали; reverse patch check 0. Дополнительно
сохранён [manifest всех 484 lifecycle artifacts](../evidence/session-transfer-lifecycle/gate-evidence-manifest.json).
Исходный [lifecycle checkpoint](../evidence/lifecycle-owner/checkpoint.json), его evidence
и предыдущая передача decoder/refill сохранены без изменений.

При передаче изменены только STATE, эта запись и audio-lifecycle task. Код после ревью
не менялся; тесты, сборки, установки и device actions ради передачи не запускались.
Прежние package144/144 и Xcode project, рабочие правки, tests/runners, ROADMAP и helpers
сохранены. User media не читали, не копировали и не меняли; reset/clean/stash/uninstall нет.

## Завершённый scope и проверки

[Задача](audio-lifecycle.md), [контракт](../../Verification/AudioFoundation/AUDIO-LIFECYCLE.md).
Verification-only AudioLifecycleOwner соединяет настоящие iOS queue/reducer, decoder/refill,
history recorder/SQLite и staged media deletion. Whole receipts проверяются целиком;
sync bounded staging отделён от async durable drain, applied/durable позиции различаются.
Для удаления нужен commit receipt точного terminal batch, одного пустого буфера недостаточно.
Readers держат registered permits до закрытия; open results и copied PCM перепроверяют revocation.

Удаление current/prepared/queued участника закрывает весь изолированный epoch: host
detach/join/stop → reader release → terminal history commit → staging/purge/settings/unlink.
Автовозобновления и подбора замены нет. Удаление unrelated track вне queue не останавливает
воспроизведение. Restore проверяет SQLite domain/media под permit; bootstrap seek происходит
до source-zero PCM, новый session/timeline хранит restart gap. Legacy numeric API сохранён.

[Первичные результаты](../evidence/lifecycle-owner/primary-complete/verification-summary.json):
**70/70 iOS Simulator TSAN**: 16 lifecycle, 18 decoder, 22 history/store, 5 deletion, 9 queue;
failed/skipped 0, runtimeWarnings []. Шесть PCM/ALAC/FLAC/AAC fixtures, оба канала, PCM error 0.
Два compiled negatives дали по одному specific expected failed XCTest. Свежие history20,
queue20groups/6fixtures/14statuses и RT10groups/6fixtures/18statuses прошли; TSAN stress
640000 frames / 30000 ordered events / loss 0. [Audit](../evidence/lifecycle-owner/verification-audit.json)
подтвердил 53 expected command statuses и совпадение source manifests.

Initial review выявил два P2: ранняя команда до history domain могла молча остановить epoch;
изменение arity receipt API ломало старый queue probe. Оба реально воспроизведены и исправлены.
[Свежее финальное ревью](../evidence/lifecycle-owner/review.json) закрыло оба P2 без новых
material findings. Дополнительный integrated test проверил manual skip и silent edit
с exact SQLite credit и вошёл в 70/70; поведенческий код при добавлении теста не менялся.

## Где мы в роадмапе и что дальше

Текущий большой [этап 2](../../ROADMAP.md#очерёдность-ближайших-этапов) — общая аудиооснова,
gapless/crossfade/EQ и подробная история — ещё открыт. Внутренняя цепочка собрана
и проверена на стенде; доставка звука в динамик/наушники и слышимость не доказаны.

Обсуждённый следующий инженерный блок — реальный выход iPhone / AVAudioSession, затем
контролируемое подключение к Playback/UI/Now Playing/системным командам с общей моделью
Classic/Modern. Проверить clocks/deadlines, фон/lock screen, interruptions, смену routes,
Bluetooth/наушники, восстановление, импорт включая MP3, seek/startup, память/энергопотребление
и starvation. Process-kill/power-loss не подтверждены reopen/fault tests.
Hosted output сейчас 48 kHz; eager preflight/replay не оптимизирован; новый coordinator
отвергает sleepDeadline, прежний held-host API сохранён. Нужна приёмка на физическом iPhone.

Crossfade и EQ остаются отдельной работой; их завершение не обязательно до первого
экспериментального подключения. После всего аудиоэтапа — Wi-Fi с небольшим native Mac
sender, затем Replay/смарт-подборки/waveform/виджеты и визуальные обновления; винил/CarPlay
и полноценный Mac-плеер — отдельные крупные этапы. Сроки не назначены.

**Это объяснение и предложение, не поручение нового этапа.** Новый чат сначала читает
AGENTS/README/STATE/эту запись, сверяет Git и checkpoint, кратко подтверждает закрытый
lifecycle scope и ограничения, затем ожидает отдельного задания. Production не переключать;
AX не возобновлять, подготовка OpenAI OSS отложена. Изменения и медиатеку сохранить.

## Ресурсы и переносимость

[Resource audit передачи](../evidence/session-transfer-lifecycle/resources.json): все 17 own
probe scratch products отсутствуют; своих builds/tests и live children нет. Native
collaboration list при передаче вернул только lead. Своя Device panel session iPhone 18 Pro
Simulator 27.3 закрыта без shutdown в завершённом gate; новых device actions нет.
Чужие xcodebuild PID38150/PPID242 и AgentDeviceRunner PID38283 на iPhone17 Simulator
снова обнаружены и сохранены; их процессы/session не закрывать. Shared caches/helpers целы.
Klang не ставили и не запускали; физических listening/UI/FPS проверок не добавилось.
Прежние установки описаны в [iphone-install](iphone-install.md).

Существенного контекста только в переписке не осталось. Сохранены компактные primary
summary/tree/action logs; исходные временные build products/xcresult удалены после экспорта,
для нового полного xcresult нужен повторный прогон. Root console export мог вернуть
`Error: No console log available`; это не выдаётся за полный console log. Live handles
и владение устройствами не переносятся: перед управлением заново проверить доступ.
Provider counter/остаток 100 turns неизвестны; compaction/new chat не означают сброс.
Новый чат автоматически не создаётся; после передачи старый чат новую работу не начинает.
