# Общая аудиооснова и подробная история

2026-12-31. Проектирование этапа 2 из [ROADMAP](ROADMAP.md). Контракт для реализации;
новый движок, EQ, crossfade и сбор подробной истории в приложение ещё не включены.
Classic и Modern продолжают работать через существующий Playback.

## Исходные факты

- [AudioSessionController](Packages/ClickWheelKit/Sources/ClickWheelUI/AudioSessionController.swift)
  последовательно открывает один AVAudioPlayer, активирует AVAudioSession и вызывает play.
  [Playback](Packages/ClickWheelKit/Sources/ClickWheelUI/Playback.swift) получает finish delegate
  и только затем через MainActor / PrototypeModel.advance запускает следующий файл.
  Подготовки соседа нет. Величина паузы текущего приложения пока не измерена.
- [PlayQueue.target](Packages/ClickWheelKit/Sources/ClickWheelUI/LibrarySettings.swift)
  меняет порядок при автоматическом repeat-all + shuffle на границе круга.
  Повторный вызов для preview и старта способен выбрать другую песню.
- [ListenProgress](Packages/ClickWheelKit/Sources/ClickWheelUI/ListenProgress.swift)
  засчитывает 75% разных участков за проход; повторное прослушивание участка
  не приближает порог. После зачёта новые участки этого прохода больше не собираются.
  [Listening](Packages/ClickWheelKit/Sources/ClickWheelUI/Listening.swift) сохраняет только
  count и last. Этого недостаточно для минут, календаря и временных периодов Replay.
- UI elapsed интерполируется через systemUptime. Pause/start/checkpoint могут
  передавать эту оценку в ListenProgress. Для новой подробной истории источник
  должен находиться у рендера; UI-часы не являются доказательством звучания.
- Проверенная среда: Xcode 27.3/27C47; приложение iOS 26, Swift language mode 6.
  Использование новых API 27 требует availability и ветки для iOS 26.

## Ответственность компонентов

| Компонент | Ответственность | Что получает UI |
| --- | --- | --- |
| PrototypeModel / PlayQueue, MainActor | Источник библиотеки, порядок и ручные изменения очереди; подготовка и commit перехода | Одна общая очередь Classic/Modern |
| Playback, MainActor | Команды, наблюдаемый текущий трек, Now Playing, системное управление | Стабильный facade с прежними play/pause/seek |
| AudioSessionController, actor | AVAudioSession, engine/декодеры, поколения операций, sample timeline и подготовка данных | Подтверждения с token/generation; ошибки |
| HistoryRecorder, actor | Упорядоченные подтверждённые интервалы/события, атомарное хранение, будущие агрегации | Готовый снимок; никакой записи в render callback |

Имена новых типов предварительные. Один владелец управляет графом/декодером. Actor сам
по себе не делает realtime callback безопасным: callback не обращается к акторам,
файлам, JSON, Observation и не создаёт Task на каждый аудиоблок. Для редких уведомлений
используется ограниченный канал с заранее выделенной памятью. Переполнение останавливает
точный учёт и сохраняет явный разрыв, а не выдуманный непрерывный интервал.

## Подготовка очереди и момент перехода

1. Взять value-copy PlayQueue и текущие loop/shuffle/source, ID трека, поколения
   transport/queue/library и настройки sleep timer. Один раз вызвать target на копии.
   Сохранить выбранный ID и получившийся порядок вместе с уникальным token.
2. Проверить наличие файла и подготовить декодер. Живая очередь, текущая песня, lyrics,
   session checkpoint и Listening пока не меняются. Повторный preview возвращает
   тот же результат; новая случайная перестановка до отмены token запрещена.
3. Непосредственно перед постановкой звука проверить поколения и sleep timer.
   При несовпадении отменить подготовку; не применять snapshot поверх новой очереди.
4. В gapless UI переключается на первый реально отрендеренный кадр следующего трека.
   При crossfade current/lyrics/Now Playing переходят к входящему треку в начале
   его положительного gain; остаток исходящего остаётся внутренним хвостом.
   Переход очереди подтверждается один раз тем же token.
5. Transport не ждёт MainActor, чтобы заполнить следующий аудиоблок. Уведомление
   о пересечении границы догоняет UI; команды в этом окне разрешаются transport
   по фактически активному token и возвращают актуальный снимок. Старые callbacks
   не могут вернуть previous current, повторить commit или квалификацию.

Поколения меняются при ручном next/previous/выборе, seek, clear/delete текущей либо
подготовленной песни, правке порядка/источника, shuffle/loop, изменении sleep timer,
пересоздании графа/маршрута. Pause сохраняет пользовательскую позицию, но аннулирует
запланированный переход; resume готовит заново. Изменение только обложки не отменяет звук.

Сохраняются действующие правила: ручной skip обходит repeat-one и циклически проходит
в обе стороны без reshuffle; automatic на конце без repeat-all останавливается;
repeat-one начинает новый проход. Sleep «до конца песни» запрещает overlap с соседом
и останавливает текущую песню, не запуская следующую. Если таймер включён уже во время
crossfade, текущим считается входящий трек; исходящий хвост завершается безопасным fade.

## Кандидат движка и границы обещаний

Рабочий кандидат — AVAudioEngine с двумя deck-узлами и ограниченной подготовкой PCM:
deck gain = ReplayGain × огибающая перехода; затем общий mixer → 10-band EQ → output.
Совместимые PCM-последовательности на одном deck планируются непрерывно по sample time;
второй deck нужен для overlap и смены декодера. Не останавливать engine/AVAudioSession
между соседними песнями. Декодирование/чтение файлов остаются вне realtime-потока.

Принципиальная возможность стыка проверяется отдельным
[SeamProbe](Verification/AudioFoundation/SeamProbe.swift): mono/stereo, 44.1/48/96 kHz,
buffer и CAF, bypass EQ, полный эталон PCM и 64 кадра тишины после конца. Каждый кейс
имеет одинаковый формат обоих источников и всего графа. Это эксперимент на macOS,
а не измерение текущего iPhone-плеера или доказательство качества новой реализации.
Результаты и контроль чувствительности: [запись этапа](.agent/tasks/audio-foundation.md).

Не подтверждены: смена sample rate/channel layout, compressed priming/padding,
FLAC/ALAC/AAC/MP3, realtime starvation, route latency, background/interruption,
Bluetooth/AirPlay и энергопотребление. До этих проверок обещание gapless ограничено
измеренным форматом. Нельзя автоматически обрезать содержательную тишину в файле.
Память ограничивается несколькими PCM-блоками и lookahead, не целым альбомом.

Crossfade: выключен по умолчанию, диапазон 1–12 s; gapless — путь без overlap.
Для коротких треков overlap ограничивается половиной меньшей доступной длительности.
Ручной skip и seek отменяют старый overlap; seek действует на отображаемый current.
Кривая gain задаётся по аудиокадрам, не таймером MainActor. Equal-power — кандидат;
для коррелированных сигналов нужен запас как минимум под сумму огибающих. Совместный
ReplayGain/EQ/headroom проверяется пиковым сигналом до выбора ограничителя/предусиления.
Отказ декодера соседа до его старта не прерывает текущую песню и не коммитит очередь.

EQ: общая настройка обеих тем, 10 полос 31.25/62.5/125/250/500 Hz, 1/2/4/8/16 kHz;
bypass по умолчанию, пресеты и пользовательские значения сохраняются отдельно от медиа.
При неподдерживаемой частоте полосы временно bypass, сохранённое значение не теряется.
Смена EQ не перезапускает песню; параметры сглаживаются. Доказательство частотной
характеристики и отсутствия клиппинга — отдельный gate, probe сейчас проверяет bypass.

## Seek, прерывания и восстановление

| Событие | Transport | История/восстановление |
| --- | --- | --- |
| Seek / серия wheel ticks | Последний sequence выигрывает; старые prepare/overlap отменены | Закрыть реальный интервал до seek, открыть новый только с возобновлением рендера; прыжок не учитывать |
| Pause / sleep deadline | Остановить оба deck, сохранить позиции активного; аннулировать callbacks | Зафиксировать последние подтверждённые кадры; пауза не добавляет секунды |
| Interruption began | Запомнить play intent, остановить/зафиксировать, инвалидировать transport generation | Новый интервал только после успешного resume и новых кадров |
| Interruption ended | Возобновить только при прежнем intent и shouldResume; ручная команда отменяет авто-resume | Никакого учёта времени самого прерывания |
| Headphones removed | Пауза по текущему правилу, не автозапускать на динамике | Граница интервала и checkpoint |
| Route/config/media services reset | Пересобрать граф в новом generation с последней подтверждённой позиции | Не считать неизвестный промежуток; записать разрыв |
| Холодный запуск | Restore paused: очередь/позиция; совместимо со старой .playback.json | Незавершённая история обрывается на последнем durable checkpoint, без дописывания до now |

Внешние команды и обе темы используют один transport. Ошибка аудио не обнуляет
медиатеку. Успешный старт подтверждается декодером; UI не выдаёт неудачную попытку
запуска за звучавший интервал. Нельзя ждать произвольный Task.sleep вместо границы рендера.

## Схема подробной истории

Старые Listening.count/last импортируются как отдельный legacy baseline без вымышленных
дат отдельных прослушиваний, минут и событий прошедших месяцев. После перехода SQLite —
единственный durable authority для новых зачётов. Совместимый снимок Listening для
обеих тем строится из baseline и новых квалификаций; settings.listening остаётся
legacy-only, новый writer не вызывает для него независимый increment. Начало доступной
подробной истории — сохранённое coverageStart; пробелы отмечаются.
Правило зачёта 75% разных участков за проход остаётся, но сбор длительности продолжается
и после зачёта. Повторное воспроизведение участка увеличивает минуты, не unique coverage.

Минимальные данные для первой реализации:

| Запись | Необходимые поля |
| --- | --- |
| Meta | schemaVersion, coverageStart, диапазоны известных разрывов, маркер завершённого legacy import |
| Legacy baseline | migrationID, trackID, count, last; уникальная пара migrationID + trackID |
| Timeline | sessionID, timelineID, ticksPerSecond, UTC anchors с их ID и отметками неоднозначности |
| Event | UUID, sessionID, sequence, timelineID, monotonic tick, passID, trackID, transportGeneration, kind/reason, UTC, timezone offset, decoder frame/format |
| Heard interval | UUID, sessionID, timelineID, passID, trackID, start/end source frames и sample rate, start/end monotonic ticks, UTC anchor ID, transportGeneration |
| Pass | passID, trackID, metadata snapshot title/artist/album/genre (только существующие поля), unique ranges, qualificationPolicy (normal / legacyAlreadyCounted), завершён/оборван |
| Qualification | passID (уникальный ключ и ссылка на Pass), qualifiedAt UTC; не более одной строки за проход |

kind/reason: started, resumed, paused, seeked, completed, skipped, interrupted, failed,
routeReset и coverageGap. UUID/sequence выделяются до отправки в store: повтор записи
после ошибки или восстановления не создаёт дубликат. Sequence монотонен в пределах
sessionID и не начинается заново при смене timelineID. Один pass продолжается после
pause/seek; явный выбор песни, repeat-one либо новый цикл создают новый pass. Restore
сохраняет passID/coverage по совместимому durable checkpoint SQLite. Новый .playback.json
содержит ссылку на passID и durable revision; устаревшая позиция/копия counted в JSON
не отменяет квалификацию и не запускает её повторно. При старом checkpoint с counted=true
создать и сохранить Pass с qualificationPolicy=legacyAlreadyCounted: минуты можно
собирать, но новой Qualification у него не будет. Следующий проход получает normal.
Это правило совместимости не восстанавливает неизвестные события прежних аварий.

Первый переход выполняется при остановленном legacy writer: сериализовать его последние
записи settings, взять один снимок count/last и в одной транзакции SQLite записать baseline,
coverageStart и маркер import для этой библиотеки. До commit новый writer не стартует.
Только доказанный rollback первого import допускает прежний путь; неизвестный исход
commit или недоступность store останавливают зачёты с notice до выяснения состояния.
После commit и при каждом запуске маркер
проверяется прежде любого increment: повторный import из settings запрещён. Сбой до commit
позволяет повторить импорт целиком; после commit используются сохранённые baseline/маркер.
Недоступный или повреждённый существующий store не считается пустым/немигрированным:
нельзя заново импортировать baseline или включать legacy writer после состоявшегося перехода.

При пересечении 75% store одной транзакцией принимает подтверждённые интервалы/события,
обновляет unique ranges и durable checkpoint Pass и вставляет Qualification по passID,
только если policy=normal и такой строки ещё нет. qualifiedAt соответствует первому
подтверждённому пересечению порога. Retry той же порции с прежними UUID/sequence и passID
идемпотентен: сбой до commit не оставляет частичного зачёта, после commit не добавляет
второй. UI получает durable revision после commit. Count = baseline.count + число
Qualification этого трека; last = максимум baseline.last и qualifiedAt. Counters —
восстанавливаемый запрос/кэш, отдельной авторитетной записи count/last для новых зачётов нет.

«Прослушано» означает подтверждённый рендер при положительном программном gain; нельзя
утверждать, что человек физически слышал звук. Нулевая системная громкость и содержательная
тишина записи этим правилом не определяются. Источник точности — decoder/render frames
и monotonic timeline. Calendar/UTC нужны для периодов; смена часов не увеличивает длительность.
При разрыве wall clock закрыть текущие интервалы и открыть новый UTC anchor, пометив
неоднозначность; непрерывный monotonic clock сохраняет timelineID.

sessionID — новый UUID каждого запуска recorder, даже если восстановлен прежний passID.
timelineID — новый UUID при старте и при сбросе/смене часов рендера или пересборке графа,
когда непрерывность tick mapping не доказана. ticksPerSecond фиксирован и положителен
внутри timeline. Все deck одного выхода используют один timeline. Интервал полуоткрытый
[start, end), end >= start; он не пересекает границу timeline или UTC anchor. Старый
timeline закрывается на последних подтверждённых кадрах до открытия нового: одновременно
учитываемых разных timeline одного выхода нет. Неизвестный промежуток — coverageGap.

Во время crossfade вести интервалы каждого трека отдельно. Общие минуты — объединение
активных интервалов **внутри каждой пары (sessionID, timelineID)** после дедупликации UUID,
затем сумма длительностей этих объединений с их ticksPerSecond. Ticks разных пар никогда
не сравниваются, UTC не используется для слияния длительностей. Два deck с 10 s overlap
в одном timeline добавляют 10 s; два запуска с одинаковыми ticks [0, 10 s) добавляют
20 s, даже с прежним passID. Минуты отдельных треков могут суммироваться больше общих
минут; UI должен объяснять это правило.
Периодные запросы режут интервалы по границам периода, не относят целый длинный интервал
к дате его окончания. Часовой пояс календаря фиксируется параметром агрегации.

Хранилище-кандидат — системный SQLite в отдельном файле внутри library root, один actor
и транзакции, индексы по времени/trackID/passID и sessionID+timelineID, уникальность
eventID, intervalID, sessionID+sequence и Qualification.passID; внешние ключи включены.
Это не массив внутри .settings.json и не полный rewrite истории на каждую секунду.
Никаких внешних пакетов/аккаунтов. До интеграции нужен storage spike с миграцией,
повреждённым файлом, нехваткой места и большим объёмом; выбор ещё не production-реализация.

Durable checkpoint: границы transport и не реже 5 s активного рендера, включая background
(события из аудиопотока, не UI таймер). Snapshot прохода, timeline/anchors, интервалы,
события и возможная Qualification записываются одной транзакцией с общей durable revision.
JSON-позиция не является вторым authority зачёта. При аварийном завершении хвост после
последней записи теряется и помечается
неполным; 5 s — целевой интервал, не гарантия при I/O ошибке. Ошибка не заменяет журнал
пустым, не сбрасывает старые counters; UI получает notice, учёт продолжает ограниченный
буфер до переполнения. Неподдерживаемую будущую схему не перезаписывать.
После перехода ошибка store также не включает параллельный legacy increment.

Удаление песни должно согласованно очистить её прежний Listening, baseline,
Qualification и остальные новые строки/metadata
по trackID, как текущее LibrarySettings.remove. Во время разработки отдельно проверить
частичный отказ удаления файлов и истории: не сообщать успех до завершения операции.
Пользовательские аудиофайлы не копируются в журнал; экспорт/backup и Replay UI — позже.

## Последовательность реализации и gates

1. **Граница PCM (текущий spike).** Эталонные same-format сэмплы и отрицательный контроль;
   затем отдельный mixed-format/codec spike. Исходный decoder пока остаётся рабочим.
2. **Transport/queue contract.** Fake renderer тестирует prepare/commit/cancel, устаревшие
   callbacks, queue edit/reshuffle, повторный commit и команды на границе. Для случайной
   очереди проверяются сохранение одной выбранной перестановки и отсутствие ранней мутации.
3. **History core/store.** Детерминированные render events; pause/seek/relisten, 75% once,
   crossfade union, midnight/timezone/clock jump, restore/deduplication, legacy counters,
   ошибка записи/схемы/удаления. Обязательные сценарии ниже; сначала fake timeline,
   затем наблюдение реального рендера.
4. **Engine adapter в приложении.** Реальные форматы импорта, лимит памяти и starvation;
   пакетные и UI регрессии очереди/restore/lyrics обеих тем. На телефоне фон, interruptions,
   маршруты и слышимый стык; новый путь включать после подтверждения этих сценариев.
5. **Crossfade/EQ.** Overlap short/repeat/sleep/seek, envelope по сэмплам, headroom и EQ
   response; настройки обеих тем. Не объявлять gapless/crossfade/EQ готовыми по одному probe.

Контрактные сценарии gate 3 — требования к будущим тестам core/store, пока не исполнены:

| Вход / точка отказа | Требуемый результат |
| --- | --- |
| Baseline count=4; один Pass пересёк 75%, затем продолжился и повторил участки | Count=5, одна Qualification; минуты растут, unique ranges не дублируются |
| Сбой перед commit пороговой порции; retry с теми же ID | До retry нет частичных строк/зачёта; после retry count=5 |
| Commit пороговой порции прошёл, подтверждение потеряно; retry, restart и старый JSON | Та же durable Qualification и count=5; JSON не отменяет её |
| Сбой до/после commit legacy import; повторный запуск с прежними settings | Baseline учитывается один раз; после commit новый writer не пишет legacy count |
| Legacy restore с counted=true, затем ещё один restart того же Pass | Policy остаётся legacyAlreadyCounted; новой Qualification нет |
| Прежний passID; два запуска recorder с ticks [0, 10 s) | Разные sessionID/timelineID, 20 s общих минут; retry интервала не добавляет время |
| Два deck с интервалами [0, 20 s) и [10, 30 s) одного timeline | Общие 30 s, по трекам суммарно 40 s |
| Reset графа/ticks внутри запуска; скачок UTC без reset ticks | Reset открывает новый timeline без неизвестного хвоста; UTC jump меняет anchor, не длительность |
| Store недоступен после миграции или новая схема неизвестна | Нет повторного import/legacy increment/перезаписи store; явный notice и ограниченный буфер |

## Первичные основания SDK

Заголовки установленного Xcode прочитаны 2026-12-31 (SDK iPhoneOS и MacOSX27.3):

- [AVAudioPlayerNode.h](/Applications/Xcode.app/Contents/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk/System/Library/Frameworks/AVFAudio.framework/Headers/AVAudioPlayerNode.h):
  nil schedule ставит материал после предыдущего; consumed callback может прийти раньше
  проигрывания, stop снимает расписание. Не вызывать stop внутри completion callback.
- [AVAudioEngine.h](/Applications/Xcode.app/Contents/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk/System/Library/Frameworks/AVFAudio.framework/Headers/AVAudioEngine.h):
  offline manual rendering не подключён к устройству, timeline начинается с нуля;
  формат выходного буфера должен совпадать с manualRenderingFormat.
- В 27 SDK старые player.play и engine.connect deprecated; throwing playAudio/connectNode
  доступны с 27. В probe стоят availability-ветки, deployment приложения остаётся iOS 26.
