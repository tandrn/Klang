#if os(iOS)
import SwiftUI
import ClickWheelCore

/// Six demo albums keep all 50 positions available for wheel calibration.
struct DemoTrack {
    let title: String
    let artist: String
    private let album: Int
    let index: Int

    private static let artists = ["Северный берег", "Анна Вальц", "Мята", "Депо", "Лето", "Двор"]
    private static let titles = [
        "Прилив", "Перевал", "Полдень", "Поздний поезд", "Окна на юг", "Тишина",
        "За маяком", "Воздух", "Пыльца", "Третий путь", "Август", "Фонари",
        "Линия воды", "Дальше гор", "В тени", "Платформа", "Балкон", "Первый снег",
        "Море внутри", "Там, где кончается дорога", "Тепло", "Два билета", "Утро", "До темноты",
        "Штиль", "На высоте", "Трава", "Пассажир", "Свет в окне", "Сирень",
        "Чайки", "Эхо", "Яблони", "Рельсы", "Дождь", "Соседи",
        "Открытое море", "Камни", "Мёд", "Встречный", "Воскресенье", "Тени",
        "Порт", "Склон", "Роса", "Полночь", "До сентября", "Скамейка",
        "Обратная волна", "Спуск"
    ]

    init(_ item: MenuItem) {
        index = item.id
        album = (item.id - 1) % Self.artists.count
        artist = Self.artists[album]
        title = Self.titles.indices.contains(item.id - 1) ? Self.titles[item.id - 1] : item.title
    }

    var description: String { "\(title), \(artist), \(index)" }

    // Load each local size once, outside the wheel's repeated selection updates.
    private static let thumbnails = images(suffix: "Small")
    private static let covers = images(suffix: "")

    private static func images(suffix: String) -> [UIImage?] {
        artists.indices.map { index in
            guard let path = Bundle.module.path(forResource: "Album\(index)\(suffix)", ofType: "jpg")
            else { return nil }
            return UIImage(contentsOfFile: path)
        }
    }

    func image(thumbnail: Bool) -> UIImage? {
        thumbnail ? Self.thumbnails[album] : Self.covers[album]
    }

    func artwork(thumbnail: Bool = false) -> Image {
        guard let cover = image(thumbnail: thumbnail) else { return Image(systemName: "music.note") }
        return Image(uiImage: cover)
    }
}
#endif
