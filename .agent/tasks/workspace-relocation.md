# Перенос рабочего каталога

2026-12-31 пользователь перенёс workspace на Desktop и попросил обновить пути везде.
Текущий workspace: `/Users/danielzanyshov/Desktop/ipod_project`, Git root — WheelPrototype/.
Ветка main, HEAD fcb574f45ec5c7880e3429ce10b78ae700f0dae7; все 49 файлов исходного
handoff-снимка совпали по SHA-256 после переноса. Код приложения не менялся.

Обновлены:
- T3 workspaceRoot проекта ipod_project и путь WheelPrototype в archived home-проекте.
- Единственное поле binaryPath соответствующего провайдера в ~/.t3/userdata/settings.json;
  новый файл существует. Модель, настройки авторизации и содержимое wrapper не менялись.
- STATE/TRANSFER, две памятки .t3-bin и шесть Markdown-файлов исторического handoff,
  включая карту кода и две копии environment docs.

Проверка rg: в действующих текстовых файлах проекта и .t3-bin старого префикса нет;
в активных settings.json его нет. Старый путь остался только в четырёх первичных JSON
исторического Handoffs (manifest/source-manifest и два test-details), внутренней Git/T3
истории, backup и usage cache. Это исторические свидетельства, не действующие ссылки;
их байты и метаданные не переписывались. Архивы не распаковывались и не переписывались.
Проверка нативных Codex config.toml двух уже известных профилей: старого префикса нет.

Текущая проверка доступности продолжается в [accessibility-checks.md](accessibility-checks.md).
