#if os(iOS)
@MainActor
final class SilentWheelHaptics: WheelHaptics {
    func prepare() {}
    func selectionChanged() {}
    func buttonPressed() {}
    func finish() {}
}
#endif
