"""Combine Klang Lab UI samples, XCTest markers and Core Animation FPS exports.
Usage: python3 summarize_phone_fps.py All32 FrameSamples
Reads All32.log, All32-toc.xml and All32-fps.xml from the current directory.
"""
from pathlib import Path
from collections import defaultdict
from datetime import datetime
import array
import csv
import math
import re
import sys
import xml.etree.ElementTree as ET

run, folder = sys.argv[1:]
log = Path(run + ".log").read_text()
starts, ends = {}, {}
for marker, case, stamp in re.findall(r"KLANG_(LAUNCH|END) [^\n]*? (test\w+)\] ([\d.]+)", log):
    if marker == "LAUNCH":
        starts.setdefault(case, float(stamp))
    else:
        ends[case] = float(stamp)
tests = dict(re.findall(r"Test Case .*? (test\w+)\]' (passed|failed|skipped)", log))
assert tests and tests.keys() <= starts.keys() and tests.keys() <= ends.keys(), "Missing test timestamps"

toc = ET.parse(run + "-toc.xml")
origin = datetime.fromisoformat(toc.findtext(".//start-date")).timestamp()
trace = ET.parse(run + "-fps.xml")
ids = {x.get("id"): x for x in trace.iter() if x.get("id")}
def number(elem):
    return float(ids.get(elem.get("ref"), elem).text)

seconds = []
for r in trace.findall(".//row"):
    t, length, rate = map(number, r[:3])
    lo = origin + t / 1e9
    hi = lo + length / 1e9
    if .8 <= hi-lo <= 1.2:
        seconds.append((lo, hi, rate))
assert seconds, "No one-second samples"

# Keep app launches separate. The first update after a relaunch isn't a stall.
samples = defaultdict(list)
for path in Path(folder).glob("test*.bin"):
    case = path.stem.split("-")[0]
    if case not in tests:
        continue
    a = array.array("d", path.read_bytes())
    if sys.byteorder != "little":
        a.byteswap()
    count = int(a[0])
    assert count < 24000, "Probe overflow"
    times = [a[1]+a[i] for i in range(2, 2+3*count, 3)]
    times = [t for t in times if starts[case] <= t <= ends[case]]
    if times:
        samples[case].append(times)
def pct(v, q):
    return sorted(v)[math.ceil(q*len(v))-1]

title = {
"AdaptiveLabels":"Длинные названия",
"AlbumsAndArtists":"Альбомы и исполнители",
"AudioOptions":"Параметры аудио",
"ClassicConveniences":"Закрепления и очередь в Classic",
"ClassicLongLyricsRotation":"Длинный текст в Classic",
"EmptyAndFiles":"Пустая медиатека и выбор файла",
"FavoritesClearance":"Последняя песня над мини-плеером",
"InteractivePlayerTransition":"Раскрытие и сворачивание плеера",
"LandscapeLyrics":"Текст в альбомной ориентации",
"LibraryControls":"Управление медиатекой",
"Listening":"История и таймер сна",
"LyricsReturn":"Закрытие текста",
"LyricsTimingTrackChange":"Сдвиг текста и смена песни",
"LyricsTrackChange":"Смена песни с открытым текстом",
"MiniGestures":"Жесты мини-плеера",
"ModernCatalog":"Каталог Modern",
"ModernConveniences":"Закрепления и очередь в Modern",
"ModernCoverPaging":"Свайпы обложек",
"ModernLongLyricsRotation":"Длинный текст в Modern",
"ModernLyricsRotation":"Поворот текста в Modern",
"ModernPlayback":"Плеер Modern",
"ModernSeekContinuity":"Плавная перемотка",
"ModernSwitch":"Переключение интерфейсов",
"Queue":"Очередь",
"ResumeAndLyrics":"Восстановление и текст",
"RotateWhileReading":"Поворот при чтении",
"ScrollTransportAndSeek":"Прокрутка, перемотка и фон",
"SearchDismissesKeyboardForPlayer":"Клавиатура поиска и плеер",
"Shelf":"Медиатека Modern",
"TwoSongCoverPaging":"Перелистывание двух песен",
"WheelHold":"Долгое нажатие на колесо",
"WordHighlight":"Подсветка слов"
}

md = [
"# Klang Lab · iPhone 17 · Release",
"",
f"Успешно {sum(v=='passed' for v in tests.values())} из {len(tests)}. Использована отдельная тестовая медиатека. Приложение работало на физическом iPhone, подключённом по кабелю.",
"",
"**Как читать таблицу**",
"",
"- Core Animation FPS — системная оценка Instruments за секунду. Взяты только целые окна между запуском приложения и окончанием сценария. В расчёт входят системные переходы. Для столбцов «Медиана» и «Пик» взяты окна, в которых Klang Lab обновлялся хотя бы 30 раз. Этот порог помогает убрать ожидания XCTest, но может скрыть медленные участки. В CSV сохранены и остальные окна.",
"- «Окна» показывает число выбранных секунд из всех доступных. Пик относится к одной секунде. Даже пик 120 не означает постоянные 120 FPS.",
"- «Пик UIKit» — максимальное число обновлений Klang Lab за окно, делённое на длительность окна. Значение может немного превышать частоту экрана из-за границ измерения.",
"- «P95, мс» — 95-й процентиль интервала между вызовами UIKit в приложении. Интервалы более 100 мс вынесены отдельно, так как могут быть и остановкой движения, и зависанием. Вызовы UIKit не гарантируют показ кадра. Это дополнительный показатель.",
"- «Итог» относится к функциональной проверке. Тестовые паузы, частота ProMotion и действия системы влияют на цифры. Сравнивать следует повторения одного жеста при сопоставимых условиях.",
"",
"| Сценарий | Итог | Окна | Медиана FPS | Пик FPS | Пик UIKit, обновл./с | P95, мс | Пауз >100 мс |",
"|---|---|---:|---:|---:|---:|---:|---:|"
]
import statistics
with open(run+"-seconds.csv","w",newline="") as out:
    table = csv.writer(out)
    table.writerow(["test","relative_s","duration_s","ca_fps","ui_updates","active"])
    for case, status in tests.items():
        updates = sorted(t for launch in samples[case] for t in launch)
        delta = [1000*(b-a) for launch in samples[case] for a,b in zip(launch,launch[1:]) if b>a]
        short = [d for d in delta if d <= 100]
        rates, cadence, total = [], [], 0
        for lo,hi,rate in seconds:
            if lo < starts[case] or hi > ends[case]:
                continue
            total += 1
            count = sum(lo<=t<hi for t in updates)
            active = count >= 30
            if active:
                rates.append(rate)
                cadence.append(count/(hi-lo))
            table.writerow([case,round(lo-starts[case],3),round(hi-lo,3),rate,count,int(active)])
        med = f"{statistics.median(rates):g}" if rates else "—"
        peak = f"{max(rates):g}" if rates else "—"
        p95 = f"{pct(short,.95):.1f}" if short else "—"
        ui_peak = f"{max(cadence):.1f}" if cadence else "—"
        verdict = {"passed":"Прошёл","failed":"Ошибка","skipped":"Пропущен"}[status]
        md.append(f"| {title.get(case[4:],case)} | {verdict} | {len(rates)}/{total} | {med} | {peak} | {ui_peak} | {p95} | {len(delta)-len(short)} |")
        if not rates:
            print("Check coverage:",case, len(updates),total)
md.extend(["","## Проверка последней строки",""])
for tab, gap in re.findall(r"KLANG_CLEARANCE (\S+) ([-\d.]+)",log):
    md.append(f"- {tab} — зазор {float(gap):.1f} пт.")
Path(run+".md").write_text("\n".join(md)+"\n")
print(len(tests),"cases",len(samples),"app samples by case",len(seconds),"Instruments windows")
