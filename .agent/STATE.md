# Текущее состояние

Обновлено: 2027-01-01, Europe/Moscow. Пользователь поручил закончить и проверить текущую
Lab-интеграцию, не трогать основной установленный Klang/медиатеку, отправить все изменения
проекта на GitHub. [Активная задача](tasks/device-output-integration.md). AX/OpenAI отложены.

## Git и сохранность

- main, исходный HEAD `19e04d8f2256197480daa0d79e9ec45bb1736585`; remote main совпал с ним.
  Проверенные рабочие изменения ещё не опубликованы; публикация поручена и завершается.
- Полный вход сохранён в evidence/device-output-final/input-sources.tar.gz, input-manifest.json
  и input-tracked.patch. Прежние490transfer artifacts сохранены; user media не читали/не меняли.
- App/Info.plist, App/WheelPrototypeApp.swift и исходный Xcode project побайтно сохранены.
  Обычный пакет снова без device define; новый движок только в staged Lab package.
- Device panel не обнаружил physical iPhone; пользователь явно разрешил devicectl только
  для KlangLab. USB iPhone17 подтверждён. Основной bundle не запускается/не устанавливается.

## Реализовано и проверено

- Pending terminal history сохраняет owner/graph до commit receipt; pause/stop/new play
  ожидают общий teardown Task. Library edit закрывает admission; новый pause отменяет resume.
- Staged deletion/recovery вместо прямого unlink; unrelated удаляется на текущем owner без
  остановки graph. Обе ветки скрывают pending durable target. Повторный импорт допускается
  после завершённого удаления и join прежних writers, до публикации новой папки.
- First fresh independent review нашёл два P2 unrelated pause/reimport tombstone. Второе
  fresh review нашло failure-hide gap; все исправлены и просмотрены без открытых material findings.
- Финальные physical faults/codecs/library/reopen/controls — 5/5 PASS на одном Lab executable.
  Шесть PCM/ALAC/FLAC/AAC fixtures, три codec passes: internalGaps/error/fault 0. Проверены
  reorder на одном graph, порог 75%, restore без двойного зачёта, clear и controls.
- iOS Simulator с TSAN: 72/72 PASS, failed/skipped 0, runtimeWarnings []. Два compiled negatives
  дали по одному ожидаемому specific failed XCTest; в каждом run совпали 194/194 source hashes.
- Mac: 59/59 XCTest. Поведенческий код после финальных проверок и ревью не менялся.
- Обычная unsigned Release iOS-сборка exit0, без установки. Stage Lab отдельно подписан.
- [Primary summary](evidence/device-output-final/verification-summary.json),
  [review](evidence/device-output-final/review.json),
  [публичный отчёт](../Verification/AudioFoundation/DEVICE-OUTPUT.md).

## Ограничения и следующее действие

- Проверить целостность исходников/документации, commit/push всех неигнорируемых изменений
  на main без force, сверить remote SHA и чистоту дерева. Результат — в
  evidence/device-output-final/publication.json. Нового product scope не начинать.
- Пользователь ответил «не слушал». Акустическая слышимость и полный ручной UI acceptance
  не подтверждены.
- Не включать новый движок в основном Klang; не удалять/не читать пользовательскую медиатеку.
  Фон/реальные routes/телефонные interruptions, MP3, process-kill/power-loss, crossfade/EQ
  и полная acoustic/physical приёмка остаются отдельными gates. Весь audio этап2 не закрыт.

## Ресурсы и бюджет

- Свой scratch указан в evidence/device-output-final/resource-paths.json. После экспорта
  компактных свидетельств закрыть только свой copied Lab workspace и убрать только свой scratch.
- Свои builds/tests и reviewer tasks завершены, live children нет. Чужие KlangQueue scratch
  и iPhone 17 Simulator PID 38150/38283 сохраняются; не закрывать чужие sessions.
- Provider counter/остаток100turns неизвестны; compaction не означает сброс квоты.
