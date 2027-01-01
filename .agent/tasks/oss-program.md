# Подготовка Klang к Codex for Open Source

2027-01-01, Europe/Moscow. **Исследование завершено; подготовка к программе отложена пользователем.**
Пользователь хочет подать Klang на программу с шестью месяцами ChatGPT Pro и попросил
изучить условия и рекомендации со скриншота. Заявка не отправлялась, лицензия не выбрана.
После обсуждения неопределённости отбора пользователь сказал «тогда не будем пока».
Не начинать лицензирование, переоформление репозитория или подачу ради программы
без новой явной просьбы. Существующая публичность репозитория не менялась.

## Проверенные основания

[Программа OpenAI](https://developers.openai.com/community/codex-for-oss) предлагает
отобранным мейнтейнерам шесть месяцев ChatGPT Pro с Codex. API credits и Codex Security
являются дополнительными возможностями с отдельной/условной оценкой.
[Форма и критерии](https://openai.com/form/codex-for-oss/) рассматривают активность
мейнтейнера, meaningful usage, adoption или пользу для экосистемы. Публичны должны быть
профиль и репозиторий; email относится к ChatGPT-аккаунту. В форме видны имя/фамилия,
email, URL профиля/репо и роль primary/core maintainer; отдельное большое эссе не показано.

Числовой порог звёзд, обязательные MIT, английский README, видео, GitHub Release,
CONTRIBUTING и CI в опубликованных критериях не указаны. Это возможные улучшения
качества проекта, а не официальный checklist. [Условия](https://learn.chatgpt.com/docs/codex-for-oss-terms)
предусматривают проверку данных/роли и отбор по усмотрению OpenAI; гарантии принятия нет.

## Состояние Klang на момент проверки

Local/remote main: 19e04d8f2256197480daa0d79e9ec45bb1736585. На входе 214/214 hashes
прошлого checkpoint совпали; все 27 dirty paths сохранены. Проверены публичная страница
и GitHub REST metadata: публичный репозиторий, создан 2026-12-30T23:29:17Z, 0 stars,
0 forks, 0 issues, один contributor/17 commits; Releases отсутствуют, license=null.
Это снимок, не постоянная характеристика и не официальная оценка заявки.

- Корневой лицензии на проект нет. Есть отдельная MIT-лицензия Paul Hudson на
  .agents/skills/swiftui-pro; она не лицензирует приложение Klang.
- README подробный, русский; есть screenshots, build instructions, ROADMAP, CHANGELOG,
  verification docs и PR template. CONTRIBUTING, SECURITY, issue templates и CI нет.
- В Git уже шесть .mov/.mp4, преимущественно Modern. Их не просматривали в этом аудите;
  не считать готовым публичным демо обеих оболочек без проверки.
- В bundled Artwork 12 JPG. Происхождение/права на распространение здесь не установлены;
  перед root license проверить их и сторонние skills, сохранить чужие notices.
- Workflow с Codex/ролями/памятью уже описан. Представлять его как воспроизводимый
  agent-assisted maintenance workflow; внешнее человеческое ревью им не подтверждено.

[GitHub о лицензировании](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/licensing-a-repository):
публичная доступность и open-source лицензия — разные вещи.
[MIT](https://choosealicense.com/licenses/mit/) допускает коммерческое использование,
модификации и распространение с сохранением notices, в том числе без публикации исходников
производного продукта. Выбор влияет на права автора, его нужно согласовать с пользователем.
Не добавлять MIT как декоративную формальность только ради формы.

## Конкретный пакет подготовки

1. Выбрать лицензию на собственный код, определить её область и оформить сторонние
   notices/происхождение ресурсов. Сохранить existing licenses и user media.
2. Короткий английский README как вход, полный русский README сохранить отдельно.
   Показать работающие функции, сборку, тесты и границы experimental audio.
3. CONTRIBUTING с воспроизведением ошибок, правилами PR, проверками и текущими полезными
   задачами. Небольшие issue templates; SECURITY с реальным каналом сообщений владельцу.
4. Воспроизводимые public checks: начать с package tests; перед CI сверить доступный
   runner/Xcode с проектом. Не выдавать локальные ignored evidence за доступные в clone.
5. Отдельное компактное описание Codex workflow: bounded tasks, role separation,
   frozen review inputs, negative controls, независимый reviewer-agent и ответственность
   ведущего за интеграцию. Использовать реальные исправления, например repeated Resume.
6. Подготовить preview release по точной ревизии и короткое демо Classic/Modern на
   разрешённых материалах. GitHub Release не равен App Store/TestFlight distribution;
   личную development-подпись не представлять как универсальную установку для всех.
7. Собрать реальные внешние отзывы/usage evidence; затем подаваться как primary
   maintainer раннего проекта, честно описывая текущий масштаб и пользу.

Главный незакрытый аргумент заявки — подтверждённая внешняя полезность. Документация
сделает проект понятнее и доступнее, но сама по себе не докажет широкое использование.
Нельзя обоснованно выразить вероятность принятия числом. Нулевые stars не названы
автоматическим основанием отказа в опубликованных условиях.

## Сохранённый результат и границы

[Источники](../evidence/oss-program-audit/sources.json),
[repository snapshot](../evidence/oss-program-audit/repository.json),
[английская заготовка](../evidence/oss-program-audit/application-notes.md),
[checkpoint](../evidence/oss-program-audit/checkpoint.json).
Код/тесты/лицензия/README/CI/releases/настройки GitHub не менялись. Builds/devices/новые
агенты не запускались, больших артефактов нет. Все app sources и FPS helpers сохранены.
Пока пользователь просил исследование; реализация пакета выше — отдельное продолжение.
Аудиооснова остаётся на history-delivery gate из [передачи](session-transfer.md).
