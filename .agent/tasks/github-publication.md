# Публикация checkpoint в GitHub

2027-01-01, Europe/Moscow. Пользователь попросил версионирование/откат и обновление GitHub.
Это новый разрешённый scope после завершённой передачи, без новой разработки приложения.

Исходная main/remote main: fcb574f45ec5c7880e3429ce10b78ae700f0dae7, tag modern-playback-seek.
Репозиторий tandrn/Klang публичный. Существующие изменения сохраняются без reset/clean/stash.
Новая контрольная ветка checkpoint/audio-foundation-2027-01-01, метка
checkpoint-2027-01-01-audio-foundation. Main остаётся прежней опубликованной точкой.

В публикацию входят app source/tests, isolated transport/history/probes, проектные инструкции,
Markdown memory, README/CHANGELOG/ROADMAP и краткий VERIFICATION. Raw .agent/evidence,
Handoff media и Klang Lab reports сохраняются локально и исключаются через .gitignore.
В опубликованном clone локальные evidence не доступны; это явно описано в README памяти.
Сканер подозрительных credential literals проверил264textfiles, кандидатов0; секреты не печатались.

План: обновить оформление, выполнить актуальные Mac package tests и generic iOS Simulator
build с отдельным scratch, независимое read-only ревью оформления и политики версий;
сохранить тематические коммиты, опубликовать ветку/tag и draft PR. Не объявлять engine
production-ready или120FPS. Последние внешние FPS helpers сохранить, не приписывать их проверки себе.
Старые primary результаты остаются в .agent/evidence; текущая source revision фиксируется отдельно.
Provider counter/остаток100turns неизвестны. Диск Mac беречь; свои scratch удалить после exports.

## Свежая проверка перед публикацией

Mac package49/49, failures0; generic iOS Simulator build exit0, warnings0, strict concurrency
complete/warnings-as-errors, signing disabled. Никакого install/UI/device. Source hashes до/после
совпали. Primary: .agent/evidence/github-publication/verification-summary.json, logs рядом redacted.
Свой scratch730843773logicalbytes удалён. Счётчик tests вычислен по49уникальным XCTest pass lines
обоих test executables; последний suite subtotal14 не является общим числом.
Git push --dry-run подтвердил запись в новую ветку. Политика: main не меняется, отдельная branch,
annotated tag, draft PR. README/CHANGELOG/VERSIONING/VERIFICATION/PR template готовы к ревью.

## Ревью и сохранение

Независимое read-only ревью семи файлов завершено без P1/P2 замечаний; source hashes
совпали. После ревью убрано устаревшее фиксированное число21 из старой инструкции
README о simulator tests; фактические49Mac tests описаны в VERIFICATION.
Снимок оформления и результат ревью сохранены локально. Итог публикации — ниже.

## Опубликованный итог

В GitHub подтверждены ветка checkpoint/audio-foundation-2027-01-01 и annotated tag
checkpoint-2027-01-01-audio-foundation. Tag commit:
19abf42b76b74fa90e8dd9a326220add420ee574; tag object:
1e4ea6e0329c6ac09f890675305b804d42dd6f33. Local/remote main остались на исходном fcb574f.
Шесть тематических коммитов опубликованы; отдельный служебный коммит сохраняет этот итог.
Main не сливается: новый README виден в ветке checkpoint, default-страница пока прежняя.

Создание draft PR через repository integration не удалось: GitHub вернул
Resource not accessible by personal access token. Ветка уже была успешно отправлена
самим инструментом; повторная проверка open PR для ветки вернула пустой список.
Текст PR сохранён локально: .agent/evidence/github-publication/pr-body.md.
Для будущего PR нужны права на создание PR; merge не выполнялся и не запрашивался.

49 уникальных XCTest cases passed, generic iOS Simulator build exit0, warnings0.
Все132source/project hashes перед публикацией совпали. Raw evidence/media не добавлены в
индекс, рабочая папка после тематических коммитов чистая. Post-review copy delta: устаревшее
число21 убрано из инструкции README; лишняя пустая строка EOF нормализована в
Verification/summarize_phone_fps.py и IDEAS-REVIEW.md. Поведение исходников не менялось.

Primary локально: review.json, commits.json, source-revision.json, verification-summary.json,
remote-checkpoint.json и final-checkpoint.json в .agent/evidence/github-publication/.
Итоговая удалённая сверка служебного коммита сохраняется в final-checkpoint.json.
