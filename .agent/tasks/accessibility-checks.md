# Проверки доступности

2026-12-31. Запрос пользователя: продолжить Reduce Motion, Dynamic Type и VoiceOver.
Проверка выполняется одним ведущим, без изменения кода приложения и переустановки.
Во время работы пользователь перенёс workspace: [состояние переноса](workspace-relocation.md).
Счётчик провайдера неизвестен.

## Среда и ресурс

iPhone 17 Simulator, iOS 27.3, local, 2CDDBD75-8EF6-4A3C-933A-8C49C2F1ECA8.
Доступ через device_open и выданный bound agent-device, сессия
t3-f8acdf4badc07f7db284c944. Не занимать вторым test runner.
Установленный com.danielzanyshov.WheelPrototype, fixture launch arguments
-WheelUITest -Lyrics -VeryLongLyrics; для Modern добавляется -Shelf.
Свежая сборка не выполнялась; идентичность установленного бинарника исходникам отдельно
не установлена. Проверка приложения в симуляторе, не физического телефона.

## Результат и смена приоритета

Пользователь остановил эту работу и попросил внести продуктовые идеи в план.
Статус: остановлено по просьбе пользователя; новых проверок и исправлений не начинать.
[Новый план](../../ROADMAP.md), [перечень выполненного и свидетельства](../evidence/accessibility/summary.json).

- Исходно Reduce Motion OFF, текст large, VoiceOver OFF.
- Нажатие координат реального переключателя (337,160) включило Reduce Motion;
  обе AX switch-ноды изменились на checked/1. Прежние неэффективные parent/leaf вводы
  не повторялись. Свидетельство: /tmp/klang-accessibility-2026-12-31/reduce-motion-on.png.
- Classic: ручная прокрутка → expand → collapse → follow выполнены; follow вернул
  выбранную playback-строку 13. Запись 6.6 с и telemetry перемещены в
  .agent/evidence/accessibility/. Кадры 0/2/4/6 с просмотрены. Активной записи нет.
- Базовый Classic audit вернул findings=[] и checks.snapshot=complete; это не проверка
  VoiceOver с включённым экранным диктором.
- Максимальный Dynamic Type accessibility-extra-extra-extra-large установлен и прочитан.
  Classic: заголовок lyrics пересекает кнопки, имя исполнителя обрезается в библиотеке
  и плеере. Modern: сортировка разбивается на узкие переносы, заголовок lyrics пересекает
  кнопки в портрете; expanded landscape помещается. Плеер Modern ограничен accessibility1
  в исходниках. Это наблюдения установленной сборки, исправления не делались.
- Modern с Reduce Motion ON: AX5 expand и landscape/portrait выполнены; обычный размер
  Modern с manual scroll/follow до смены приоритета не проверен полностью.
- VoiceOver остался OFF: semantic и coordinate нажатия на его системную строку не открыли
  экран. После двух неэффективных вводов попытки прекращены; реальный диктор не проверен.
  AX-кнопки lyrics именованы, текущая строка имеет selected. В Modern-дереве при lyrics
  присутствует фоновый интерфейс; возможный выход фокуса диктора не подтверждён.
- Classic audit: 0 замечаний при checks.snapshot=complete; визуальные дефекты пропущены.
  Modern AX5 audit: 29 сырых замечаний сохранены; заключение о соответствии не делалось.
  Custom actions прочитаны инструментом частично, отсутствие в дереве не доказывает их отсутствие.

## Ресурсы после остановки

Текст large прочитан после восстановления, Reduce Motion OFF подтверждён обеими switch
нодами, VoiceOver не включался; ориентация portrait. Собственный bound session закрыт.
Сборок, записей, UI-команд и подагентов нет. Скриншоты и JSON перенесены из временной папки
в .agent/evidence/accessibility/; исходный /tmp может быть очищен.
