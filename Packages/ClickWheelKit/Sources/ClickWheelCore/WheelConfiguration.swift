import Foundation

/// All gesture, acceleration, hit-test and spring tuning lives here.
/// Angles are degrees, speeds degrees/second, distances points, times seconds.
public struct WheelConfiguration: Equatable, Sendable {
    public var degreesPerStep = 12.0
    public var slowSpeed = 90.0
    public var fastSpeed = 540.0
    public var maximumGain = 3.0
    public var reversalHysteresis = 2.0
    public var rotationStartDegrees = 5.0
    public var tapSlop = 8.0
    public var maximumTapDuration = 0.35
    public var menuHalfAngle = 26.0
    public var maximumStepsPerUpdate = 8
    public var minimumSampleInterval = 1.0 / 240.0
    public var maximumSampleGap = 0.25
    public var innerRingRatio = 0.44
    public var centerHitRatio = 0.39
    public var singularityRatio = 0.20
    public var springResponse = 0.24
    public var springDamping = 0.82
    public var pressedScale = 0.97

    public init() {}

    public func gain(at speed: Double) -> Double {
        let low = max(0, slowSpeed)
        let high = max(low + 1, fastSpeed)
        let t = min(1, max(0, (abs(speed) - low) / (high - low)))
        return 1 + (max(1, maximumGain) - 1) * t * t * (3 - 2 * t)
    }
}
