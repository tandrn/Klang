import Foundation

/// Classifies a single touch, preserves capture beyond the annulus and
/// permanently disqualifies a tap once rotation/movement starts.
public struct WheelTouchSession: Sendable {
    private enum Origin: Equatable, Sendable { case center, ring }
    private var origin: Origin?
    private var initialZone: WheelPressZone?
    private var start = WheelPoint(x: 0, y: 0)
    private var startTime = 0.0
    private var lastTime = 0.0
    private var lastAngle: Double?
    private var beforeRotation = 0.0
    private var tapEligible = false
    public private(set) var isRotating = false
    public private(set) var pressedZone: WheelPressZone?
    public var isPressed: Bool { pressedZone != nil }
    private var engine = WheelGestureEngine()

    public init() {}

    public mutating func begin(point: WheelPoint, radius: Double, time: Double,
                               configuration c: WheelConfiguration) -> Bool {
        cancel()
        guard radius > 0 else { return false }
        let ratio = point.radius / radius
        if ratio <= c.centerHitRatio {
            origin = .center
        } else if ratio >= c.innerRingRatio && ratio <= 1 {
            origin = .ring
        } else { return false }
        start = point
        startTime = time
        lastTime = time
        lastAngle = point.angle
        tapEligible = true
        initialZone = origin == .center ? .center : Self.zone(point, configuration: c)
        pressedZone = initialZone
        return true
    }

    public mutating func move(point: WheelPoint, radius: Double, time: Double,
                              selection: Int, count: Int, configuration c: WheelConfiguration) -> WheelAction {
        guard let origin else { return .none }
        if point.distance(to: start) > c.tapSlop {
            tapEligible = false
            pressedZone = nil
        }
        guard origin != .center else { return .none }
        guard point.radius >= radius * c.singularityRatio else {
            // Near the center angle is unstable. Re-anchor when leaving it.
            lastAngle = nil
            lastTime = time
            beforeRotation = 0
            engine.reset()
            tapEligible = false
            pressedZone = nil
            return .none
        }
        guard let previousAngle = lastAngle else {
            lastAngle = point.angle
            lastTime = time
            return .none
        }
        guard time > lastTime else { return .none }
        let delta = WheelGestureEngine.shortestDelta(from: previousAngle, to: point.angle)
        let dt = time - lastTime
        lastAngle = point.angle
        lastTime = time
        var effectiveDelta = delta
        var effectiveTime = dt
        if !isRotating {
            beforeRotation += delta
            guard abs(beforeRotation) >= c.rotationStartDegrees else { return .none }
            isRotating = true
            tapEligible = false
            pressedZone = nil
            effectiveDelta = beforeRotation
            effectiveTime = max(dt, time - startTime)
            beforeRotation = 0
        }
        let steps = engine.advance(deltaDegrees: effectiveDelta, elapsed: effectiveTime,
                                   selection: selection, count: count, configuration: c)
        return steps == 0 ? .none : .scroll(steps)
    }

    public mutating func end(point: WheelPoint, radius: Double, time: Double,
                             configuration c: WheelConfiguration) -> WheelAction {
        defer { cancel() }
        guard let origin, tapEligible, !isRotating,
              time >= startTime,
              point.distance(to: start) <= c.tapSlop else { return .none }
        if origin == .center, time - startTime >= 0.6, point.radius <= radius * c.centerHitRatio {
            return .options
        }
        guard time - startTime <= c.maximumTapDuration else { return .none }
        switch origin {
        case .center: return point.radius <= radius * c.centerHitRatio ? .select : .none
        case .ring:
            guard radius > 0, (c.innerRingRatio...1).contains(point.radius / radius),
                  let initialZone, Self.zone(point, configuration: c) == initialZone else { return .none }
            switch initialZone {
            case .menu: return .menu
            case .previous: return .previous
            case .next: return .next
            case .playPause: return .playPause
            case .center: return .none
            }
        }
    }

    public mutating func cancel() {
        origin = nil
        initialZone = nil
        lastAngle = nil
        beforeRotation = 0
        tapEligible = false
        isRotating = false
        pressedZone = nil
        engine.reset()
    }

    private static func zone(_ point: WheelPoint, configuration c: WheelConfiguration) -> WheelPressZone? {
        let angle = point.angle
        if abs(WheelGestureEngine.shortestDelta(from: -90, to: angle)) <= c.menuHalfAngle { return .menu }
        if abs(angle) <= 26 { return .next }
        if abs(angle) >= 154 { return .previous }
        if abs(angle - 90) <= 26 { return .playPause }
        return nil
    }
}
