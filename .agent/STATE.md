# Текущее состояние

Обновлено: 2027-01-01, Europe/Moscow. Порученный блок Klang Lab завершён, проверен
и опубликован на GitHub; основной установленный Klang и медиатека сохранены.
[Завершённая задача](tasks/device-output-integration.md). AX/OpenAI отложены.

## Git и сохранность

- main: весь проверенный snapshot опубликован коммитом
  `f1ed6fbf3c89435f68c5cdfb6f241611c772c572`; remote main сверен, дерево было чистым.
  После него — только итоговый checkpoint памяти. Точный итоговый HEAD/remote и clean status:
  [publication.json](evidence/device-output-final/publication.json). Force push не использован.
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

- Порученный Lab-блок и публикация завершены. Все executable sources совпали с проверенным
  manifest; JSON/Python/symlinks, 307 локальных Markdown-ссылок и staged diff проверены.
  Следующий product scope отдельно не поручен; автоматически его не начинать.
- Пользователь ответил «не слушал». Акустическая слышимость и полный ручной UI acceptance
  не подтверждены.
- Не включать новый движок в основном Klang; не удалять/не читать пользовательскую медиатеку.
  Фон/реальные routes/телефонные interruptions, MP3, process-kill/power-loss, crossfade/EQ
  и полная acoustic/physical приёмка остаются отдельными gates. Весь audio этап2 не закрыт.

## Ресурсы и бюджет

- Компактные primary results и Lab build metadata сохранены в evidence/device-output-final.
  Свой copied Lab workspace закрыт, свой scratch удалён после экспорта (около 1.05 GB).
  [Очистка](evidence/device-output-final/resource-cleanup.json). Установленный Lab сохранён.
- Свои builds/tests и reviewer tasks завершены, live children нет. Чужие KlangQueue scratch
  и iPhone 17 Simulator PID 38150/38283 сохраняются; не закрывать чужие sessions.
- Provider counter/остаток100turns неизвестны; compaction не означает сброс квоты.
