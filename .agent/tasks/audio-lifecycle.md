# Общий hosted history / SQLite / media lifecycle

2027-01-01, Europe/Moscow. Пользователь поручил следующий ограниченный этап после
decoder/refill. Production не переключать; рабочие изменения и медиатеку сохранить.
AX/OpenAI остаются отложенными. **Ограниченный hosted gate завершён**, проверки и
свежее независимое ревью приняты. Production остаётся прежним.

## Вход и контракт

main HEAD19e04d8f2256197480daa0d79e9ec45bb1736585, индекс пуст. Перед кодовыми изменениями
сохранены [entry checkpoint](../evidence/lifecycle-owner/entry-checkpoint.json),
[405 input files](../evidence/lifecycle-owner/input-working-tree.json),
[binary patch с untracked](../evidence/lifecycle-owner/input-working.patch); reverse check0.
[Контракт](../../Verification/AudioFoundation/AUDIO-LIFECYCLE.md).

Один MainActor AudioLifecycleOwner компонует реальный decoder/refill, whole-receipt
queue owner, sync history staging → async Recorder/SQLite drain и StagedMediaDeletion.
Decoder owns registered permits до фактического закрытия readers; публикация повторно
проверяет revoked permit. Deletion queue participant закрывает весь изолированный epoch:
actual host detach/join/stop → graph confirmation/readers release → exact terminal
batch commit → persisted staging/purge/settings/unlink. Нет auto-resume после удаления.
Unrelated track вне queue не останавливает playback. Restore перепроверяет exact domain
под permit и публикует bootstrap seek до source0 PCM; новый session/timeline/restart gap.

## Проверка и ресурсы

Исследователь read-only нашёл конкретные стыки: Late Arm binding, silent invalidate,
терминальный ticket вместо empty FIFO и revoked copied packet. Код пишет только lead.
Final [primary](../evidence/lifecycle-owner/primary-complete/verification-summary.json):
70/70 iOS TSAN (16 lifecycle+18 decoder+22 history/store+5 deletion+9 queue), failed/skipped0,
runtimeWarnings[]. Оба compiled variants terminal/receipt дали по одному конкретному
expected failed XCTest. Свежие history20/negative/typecheck, queue20groups/6fixtures/14exits
и realtime10groups/6fixtures/18exits+Cstress640000frames/30000events/loss0 прошли; PCMerror0.
[Audit](../evidence/lifecycle-owner/verification-audit.json):53expected command statuses,
170/170 source hashes каждого из трёх iOS runs,19history+24queue+21RT+10frozen совпали.
[Final frozen input](../evidence/lifecycle-owner/review-complete-source-revision.json),
[дельта против входной dirty версии](../evidence/lifecycle-owner/review-complete-delta.patch).
[Свежий финальный review](../evidence/lifecycle-owner/review.json): оба P2 закрыты,
новых material findings нет. После69/69 reviewer отметил coverage gap silent invalidate;
добавлен bounded integrated manual skip/one-frame PCM/silent repeat edit → exact SQLite
credit test. Он вошёл в70/70; поведенческий код при добавлении теста не менялся.

[Initial review](../evidence/lifecycle-owner/review-initial.json) нашёл два P2: startup
request до history domain мог молча остановить epoch; изменение receipt API ломало
старый queue probe. Первый воспроизведён двумя actual failed XCTest; второй — actual
compile failure. Синхронный startup reject и additive whole-receipt API исправили оба.
Оба новых startup regressions входят в70/70; старый queue probe теперь снова проходит.
Initial narrow execution обнаружил 63-character synthetic ID; fixture исправлен до
64-character canonical ID, последующие 11/11 и 67/67 прошли. Это не кодовый media defect.
Lead-owned iPhone18Pro Simulator27.3/1DAE8B69... был открыт через Device panel и закрыт
без shutdown. Klang не ставили/не запускали. [Resource audit](../evidence/lifecycle-owner/resources.json):
все17own probe scratch products удалены; своих builds/tests нет, чужой runner38150/iPhone17 сохранён.
Xcode27.3/27C47 проверен. Provider counter/остаток100turns неизвестны.

## Следующее действие и ограничения

[Final checkpoint](../evidence/lifecycle-owner/checkpoint.json),
[manifest](../evidence/lifecycle-owner/final-working-tree.json),
[полный patch](../evidence/lifecycle-owner/final-working.patch). Рабочая dirty папка
и compact local evidence нужны для продолжения; commit/push нет. Подготовлена
[передача следующему чату](session-transfer.md) по TRANSFER.md:
[transfer checkpoint](../evidence/session-transfer-lifecycle/checkpoint.json),
[проверка целостности](../evidence/session-transfer-lifecycle/final-integrity.json).
Входные 410/410 working files и все 484 lifecycle artifacts сверены; во время передачи
изменены только три memory-файла, код после review не менялся, тесты заново не запускались.
Ожидать отдельного поручения, следующий gate не начинать автоматически. Hardware delivery/audibility, production
Playback/UI/AVAudioSession, clocks/deadlines/routes/background/interruptions, process kill/
power loss, MP3/fast seek/crossfade/EQ и physical acceptance остаются отдельными gates.

В объяснении роадмапа следующий блок предложен как real iPhone output/AVAudioSession
и контролируемая app integration; он не поручен. Crossfade/EQ не обязательны до первого
экспериментального подключения. Общий этап 2 остаётся открыт; Wi-Fi/native Mac sender позже.
После ответа передачи текущий чат прекращает изменения, следующий принимает single writer.
