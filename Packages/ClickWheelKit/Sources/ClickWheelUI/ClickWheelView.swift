#if os(iOS)
import SwiftUI
import ClickWheelCore

struct ClickWheelView: View {
    let model: PrototypeModel

    var body: some View {
        WheelSurface(configuration: model.configuration, pressedZone: model.pressedZone,
                     playing: model.playback.playing, inPlayer: model.inPlayer || model.insideAlbum || model.panel != nil, editing: model.editor != nil,
                     favorite: model.showsHeart ? model.isFavorite : nil)
            .overlay { WheelTouchCapture(model: model) }
            .aspectRatio(1, contentMode: .fit)
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("wheel")
            .accessibilityLabel("Колесо управления")
            .accessibilityValue(model.wheelValue)
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: model.apply(.scroll(1))
                case .decrement: model.apply(.scroll(-1))
                @unknown default: break
                }
            }
            .accessibilityAction(named: Text("Действия с песней")) { model.apply(.options) }
            .accessibilityAction { model.apply(.select) }
            .accessibilityAction(named: Text("Следующий")) { model.apply(.next) }
            .accessibilityAction(named: Text("Предыдущий")) { model.apply(.previous) }
            .accessibilityAction(named: Text(model.isFavorite ? "Убрать из избранного" : "В избранное")) {
                if let song = model.actionTrack { model.perform(.favorite(song.id)) }
            }
            .accessibilityAction(named: Text("Пуск или пауза")) { model.apply(.playPause) }
            .accessibilityAction(named: Text("Выбрать")) { model.apply(.select) }
            .accessibilityAction(named: Text("Назад")) { model.apply(.menu) }
    }
}
#endif
