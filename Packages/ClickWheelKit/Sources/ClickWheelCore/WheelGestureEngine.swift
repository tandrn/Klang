import Foundation

/// A pure, deterministic angular quantizer. One call = at most one list update.
/// No timer, animation, inertia or queued steps.
public struct WheelGestureEngine: Sendable {
    public private(set) var remainder = 0.0
    private var direction = 0
    private var oppositeTravel = 0.0

    public init() {}

    public mutating func reset() {
        remainder = 0
        direction = 0
        oppositeTravel = 0
    }

    /// Returns signed *actual* index change, not the number of attempted steps.
    public mutating func advance(
        deltaDegrees: Double, elapsed: Double, selection: Int, count: Int,
        configuration c: WheelConfiguration
    ) -> Int {
        guard count > 0, selection >= 0, selection < count,
              deltaDegrees.isFinite, elapsed.isFinite, elapsed > 0 else { return 0 }
        guard deltaDegrees != 0 else { return 0 }

        let sign = deltaDegrees > 0 ? 1 : -1
        var distance = abs(deltaDegrees)
        if direction == 0 {
            direction = sign
        } else if sign != direction {
            oppositeTravel += distance
            guard oppositeTravel >= max(0, c.reversalHysteresis) else { return 0 }
            // Only confirmed reversal clears previous fractional progress.
            // Count all new reverse travel, including the hysteresis distance.
            distance = oppositeTravel
            remainder = 0
            oppositeTravel = 0
            direction = sign
        } else if oppositeTravel > 0 {
            // Returning from a small jitter should not count the same arc twice.
            let recovered = min(distance, oppositeTravel)
            oppositeTravel -= recovered
            distance -= recovered
            guard distance > 0 else { return 0 }
        }

        if (selection == 0 && sign < 0) || (selection == count - 1 && sign > 0) {
            remainder = 0
            oppositeTravel = 0
            return 0
        }

        let speed = abs(deltaDegrees) / max(c.minimumSampleInterval, elapsed)
        // Long gaps cannot generate a high-speed catch-up. Preserve fractional
        // travel so a slow stop/start still has exactly one item per full step.
        let gain = elapsed > c.maximumSampleGap ? 1 : c.gain(at: speed)
        let step = max(1, c.degreesPerStep)
        remainder += distance * gain
        let available = sign > 0 ? count - 1 - selection : selection
        let whole = floor(remainder / step + 1e-10)
        guard whole >= 1 else { return 0 }
        let limit = min(available, max(1, c.maximumStepsPerUpdate))
        let actual = Int(min(whole, Double(limit)))
        // Drop excess integer steps rather than queueing them for later.
        remainder = max(0, remainder - whole * step)
        if actual == available { remainder = 0; oppositeTravel = 0 }
        return actual * sign
    }

    public static func shortestDelta(from: Double, to: Double) -> Double {
        var delta = (to - from).truncatingRemainder(dividingBy: 360)
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        return delta
    }
}
