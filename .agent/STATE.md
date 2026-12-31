# Текущее состояние

Обновлено: 2027-01-01, Europe/Moscow. **Публикация контрольной версии в GitHub в работе.**

## Текущий запрос

- Пользователь спросил про откат и попросил обновить GitHub, аккуратно оформить репозиторий.
  Это новый разрешённый scope после [передачи engine этапа](tasks/session-transfer.md).
  [Активная задача](tasks/github-publication.md).
- Репозиторий tandrn/Klang публичный; исходная main/remote main и tag modern-playback-seek:
  fcb574f45ec5c7880e3429ce10b78ae700f0dae7. Последние изменения были незакоммичены.
- Создаётся отдельная ветка checkpoint/audio-foundation-2027-01-01 и метка
  checkpoint-2027-01-01-audio-foundation. Main сохраняется; force-push/reset/clean не нужны.
- README/CHANGELOG/docs оформляют обзор, статус функций, проверки и возврат к версии.
  Raw evidence, новые видео/скриншоты Handoff и Klang Lab reports остаются локальными.
  Проектные исходники, тесты, Markdown memory и инструкции публикуются.

## Engine и незавершённый продукт

- [Offline engine probe](tasks/engine-adapter.md) завершён с независимым ревью: prior P2
  negative control исправлен, новых существенных P1/P2 нет. 6/6 chains, 5/5 fault checks,
  TSAN1280000frames, same-format12/12, iOS26 typecheck. Код движка в приложение не включён.
- [Transport](tasks/transport.md) и [history core/store](tasks/history.md) изолированно проверены.
  Подробный статус публично описан в [VERIFICATION](../docs/VERIFICATION.md).
- После публикации следующий audio gate — fixed pass frame domain/duration и seek/restore,
  затем commands/cancellation, реальная история, staged deletion и physical acceptance.
  MP3/realtime/background/routes/crossfade/EQ остаются открытыми. AX не возобновлять.

## Проверки и сохранность

Свежие Mac package tests 49/49 и generic iOS Simulator build exit0, warnings0,
без install/uninstall/device. Независимое read-only ревью оформления завершено: существенных P1/P2 замечаний нет.
Сырые первичные результаты остаются в .agent/evidence, публичный clone их не содержит.
Внешние ModernLibrary/prepare_phone_tests/FPS helpers и reports сохраняются на месте;
engine source seven-file revision проверена ранее. Музыку пользователя не трогать.
Счётчик провайдера/остаток100turns неизвестны; scratch удалить после сохранения итогов.
