import Foundation

/// Coordinates relative to the wheel's center; positive y is downward.
public struct WheelPoint: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }

    public var radius: Double { hypot(x, y) }
    public var angle: Double { atan2(y, x) * 180 / .pi }
    public func distance(to other: Self) -> Double { hypot(x - other.x, y - other.y) }
}
