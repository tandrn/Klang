# Текущее состояние

Обновлено: 2027-01-01, Europe/Moscow. **Контрольная версия опубликована в GitHub.**

## Последний результат

- Пользователь попросил версионирование/откат и аккуратное обновление GitHub.
  [Задача публикации](tasks/github-publication.md): branch и annotated tag проверены на remote.
- Ветка: checkpoint/audio-foundation-2027-01-01. Метка:
  checkpoint-2027-01-01-audio-foundation → 19abf42b76b74fa90e8dd9a326220add420ee574.
  Шесть тематических коммитов сохраняют app, transport, history, probes, workflow и docs.
  Следующий служебный коммит сохраняет этот итог; tag остаётся точным снимком исходников.
- Local/remote main и modern-playback-seek сохранены:
  fcb574f45ec5c7880e3429ce10b78ae700f0dae7. Force-push/reset/clean/stash не применялись.
- README/CHANGELOG/ROADMAP/docs оформлены в опубликованной ветке. Главная страница
  default main остаётся прежней до слияния. PR не создан: GitHub вернул
  Resource not accessible by personal access token. Push ветки/tag доступен;
  список open PR для этой ветки пуст. Не пытаться обходить ограничения доступа.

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
