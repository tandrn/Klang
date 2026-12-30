public enum WheelAction: Equatable, Sendable {
    case none, options
    case scroll(Int)
    case previous, next, playPause
    case menu
    case select
}
