#if os(iOS)
import UIKit

@MainActor
public protocol WheelHaptics: AnyObject {
    func prepare()
    func selectionChanged()
    func buttonPressed()
    func finish()
}

/// Replace this adapter with Core Haptics without changing the engine or views.
@MainActor
public final class SystemWheelHaptics: WheelHaptics {
    private let selection = UISelectionFeedbackGenerator()
    private let button = UIImpactFeedbackGenerator(style: .soft)
    public init() {}
    public func prepare() { selection.prepare(); button.prepare() }
    public func selectionChanged() { selection.selectionChanged(); selection.prepare() }
    public func buttonPressed() { button.impactOccurred(); button.prepare() }
    public func finish() {}
}
#endif
