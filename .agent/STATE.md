# Текущее состояние

Обновлено: 2027-01-01, Europe/Moscow. **Main в GitHub обновлена через PR #1.**

## Последний результат

- Публикация и обновление main завершены: [задача](tasks/github-publication.md).
  Пользователь обновил права токена и явно разрешил слияние в main.
- [PR #1](https://github.com/tandrn/Klang/pull/1) merged; merge commit:
  76b0ed0f5198c161f44318ba88353f9648fd4321. Локальная рабочая ветка main обновлена fast-forward.
  README/CHANGELOG/ROADMAP/docs теперь доступны в основной ветке GitHub.
- В merge сохранены все тематические коммиты. Прежняя версия:
  modern-playback-seek → fcb574f45ec5c7880e3429ce10b78ae700f0dae7.
  Контрольная метка checkpoint-2027-01-01-audio-foundation →
  19abf42b76b74fa90e8dd9a326220add420ee574. Обе метки сохранены.
- PR head b0392fe44fb1784980444686036bbdeabd1e7ddf: конфликтов и unresolved threads0,
  GitGuardian Security Checks success, pending/failed0. Служебный коммит после merge
  обновляет только Markdown-статус; окончательная remote-сверка сохраняется локально.
  Force-push/reset/clean/stash не применялись. Проблема прав на создание PR устранена.

## Engine и следующий этап

- [Offline engine probe](tasks/engine-adapter.md) завершён с независимым ревью: prior P2
  negative control исправлен, новых существенных P1/P2 нет. 6/6 chains, 5/5 fault checks,
  TSAN1280000frames, same-format12/12, iOS26 typecheck. Engine в приложение не включён.
- [Transport](tasks/transport.md) и [history](tasks/history.md) изолированно проверены.
  Публичный статус и ограничения: [VERIFICATION](../docs/VERIFICATION.md).
- Следующий audio gate при новом запросе — fixed pass frame domain/duration и seek/restore,
  затем commands/cancellation, реальная история, staged deletion и physical acceptance.
  MP3/realtime/background/routes/crossfade/EQ открыты. AX не возобновлять.

## Проверки и сохранность

Свежие Mac package49/49 и generic iOS Simulator build exit0, warnings0; без install/UI/device.
Publication review завершён без существенных P1/P2. Все132source hashes совпали с тестами.
После ревью исправлены только устаревшее число tests в README и пустые строки EOF в двух
новых файлах. Raw evidence и Handoff/Klang Lab reports сохранены локально и исключены из Git.
Primary publication results: .agent/evidence/github-publication/. Чистый clone их не содержит.
Предыдущая [передача](tasks/session-transfer.md) историческая: её Git HEAD предшествует коммитам
публикации; неизменность исходников подтверждается hashes, не старым значением HEAD.
Свой scratch730843773logicalbytes удалён. Чужие процессы/кэши и музыка не затронуты.
Счётчик провайдера/остаток100turns неизвестны. Новую разработку в этом scope не начинать.
