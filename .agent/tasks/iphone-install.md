# Установка текущего Klang на физические iPhone

2027-01-01, Europe/Moscow. **Последняя явная просьба: iPhone 15 по кабелю — выполнена.**
Подготовку к Codex for Open Source пользователь отложил; лицензирование и заявка
не выполняются без новой просьбы. Audio implementation в этом этапе не менялась.

## iPhone 15

- devicectl подтвердил физический iPhone15,4 / iOS 26.3.1 (a), Developer Mode enabled.
  Выбран именно iPhone 15, отдельный от ранее обновлённого iPhone 17.
- main и remote main совпали: 19e04d8f2256197480daa0d79e9ec45bb1736585. На входе
  215/215 hashes и 28 dirty paths сохранены. Production app source прежние.
- Собран текущий **Release Klang 0.2 (1)** с прежним Playback, bundle ID
  com.danielzanyshov.WheelPrototype. Новый engine/History writer не включены.
- Xcode 27.3/27C47, deployment iOS 26, build exit 0, codesign strict/deep verify 0.
  Одно tool warning: AppIntents metadata extraction skipped без framework dependency.
  Existing provisioning profile допускает это устройство.
- Установка поверх существующего приложения через devicectl: success, installed metadata
  прочитана обратно. Uninstall/fixture seeding/launch не выполнялись.
- До/после совпал SHA-256 канонического списка (relative name, size, mtime) всех
  60 обычных файлов Music. Сохранились 14 track.json, 5 FLAC и 9 M4A, .settings.json
  и .playback.json. Пропавших/изменённых записей 0. Это проверка метаданных файлов,
  не сравнение audio payload и не физический listening/UI/FPS тест.
- Development-подпись до **2027-01-06 16:46 МСК**. После истечения нужна новая подпись.

[Build](../evidence/iphone15-install/release-build.json),
[product/signing](../evidence/iphone15-install/release-product.json),
[installation verification](../evidence/iphone15-install/installation-verification.json),
[before](../evidence/iphone15-install/library-preinstall.json),
[after](../evidence/iphone15-install/library-after.json). В snapshots только агрегаты
и hashed file paths/size/mtime; аудио, тексты и обложки не читались и не копировались.

## Предыдущая установка iPhone 17

В этом же чате ранее поставлен Release 0.2 (1) на iPhone 17 по отдельной просьбе.
Post-install listing подтвердил 370 FLAC и метаданные; полного before/after manifest
тогда не было, data-container UUID изменился.
[Отдельное verification](../evidence/roadmap-handoff/installation-verification.json).
На iPhone 17 при последней установке на iPhone 15 действий не выполнялось.

## Ресурсы и продолжение

Свой Release scratch удалён; [измеренный учёт](../evidence/iphone15-install/disk-cleanup.json).
Бинарник/dSYM на Mac не сохранены. Общие caches/runner и пользовательские медиа не трогались.
Новых агентов/тестов/ручного UI управления нет; активных своих build/device sessions нет.
Рабочие source changes и оба FPS helper сохранены. [Текущий checkpoint](../evidence/iphone15-install/checkpoint.json).
Следующий audio gate — [history delivery](history-delivery.md);
[передача](session-transfer.md) актуализирована. Счётчик провайдера неизвестен.
