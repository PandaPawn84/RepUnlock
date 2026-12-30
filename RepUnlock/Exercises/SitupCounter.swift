import Foundation

/// Counts sit-ups, seen from the side.
///
/// Uses the angle of your torso (shoulders to hips) against the floor:
/// lying back is under 30°, sitting up is over 65°. A rep is down → up → counted,
/// and you must lie back down before the next one.
final class SitupCounter: RepCounter {
    struct Thresholds {
        /// Torso angle (degrees from flat) that counts as lying down.
        var downAngle = 30.0
        /// Torso angle that counts as sitting up.
        var upAngle = 65.0
        /// A rise past this that falls back without reaching `upAngle` is "not high enough".
        var partialAngle = 45.0
        var minRepSeconds = 0.8
        var trackingGrace = 0.7
    }

    private enum Phase { case notReady, down, up }

    private(set) var reps = 0
    private(set) var debugInfo = ""
    let bodyIsHorizontal = true
    private let limits: Thresholds
    private var phase = Phase.notReady
    private var highestSinceDown = 0.0
    private var lastRepTime = -Double.infinity
    private var lastSeenTime = -Double.infinity
    private var lastFeedback = RepFeedback("Lie down sideways to the camera")
    private var hips = PointAnchor()
    private var angleSmoother = Smoother(size: 3)
    private var latch = FeedbackLatch()

    init(thresholds: Thresholds = Thresholds()) {
        limits = thresholds
    }

    func process(_ frame: PoseFrame?, at time: TimeInterval) -> RepFeedback {
        let feedback = evaluate(frame, at: time)
        lastFeedback = feedback
        return feedback
    }

    private func evaluate(_ frame: PoseFrame?, at time: TimeInterval) -> RepFeedback {
        let shoulder = frame.flatMap { SquatCounter.average(.leftShoulder, .rightShoulder, in: $0) }
        let rawHip = frame.flatMap { SquatCounter.average(.leftHip, .rightHip, in: $0) }
        let torso = shoulder.flatMap { s in rawHip.map { Geometry.distance(s, $0) } } ?? 100
        let hip = hips.update(with: rawHip, tolerance: torso * 0.5)

        guard let shoulder, let hip else {
            debugInfo = "Can't see: " + (frame == nil ? "person" : shoulder == nil ? "shoulders" : "hips")
            if phase != .notReady && time - lastSeenTime < limits.trackingGrace { return lastFeedback }
            phase = .notReady
            return latch.pass(RepFeedback("Make sure your whole body is in view", .warning), at: time)
        }
        lastSeenTime = time

        // Positive when the shoulders are above the hips.
        let raw = Geometry.tiltFromHorizontal(shoulder, hip) * (shoulder.y >= hip.y ? 1 : -1)
        let angle = angleSmoother.add(raw)
        debugInfo = String(format: "torso %.0f° · %@", angle, "\(phase)")

        switch phase {
        case .notReady:
            guard angle < limits.downAngle else {
                return latch.pass(RepFeedback("Lie back to start"), at: time)
            }
            phase = .down
            highestSinceDown = angle
            return latch.pass(RepFeedback("Ready — sit up"), at: time)

        case .down:
            highestSinceDown = max(highestSinceDown, angle)
            if angle >= limits.upAngle {
                phase = .up
                guard time - lastRepTime >= limits.minRepSeconds else {
                    return latch.pass(RepFeedback("Slow down a little"), at: time)
                }
                reps += 1
                lastRepTime = time
                return latch.hold(RepFeedback("\(reps)", .good), at: time, for: 1)
            }
            if angle < limits.downAngle && highestSinceDown >= limits.partialAngle {
                highestSinceDown = angle
                return latch.hold(RepFeedback("Not high enough — sit all the way up", .warning), at: time)
            }
            if angle < limits.downAngle { highestSinceDown = angle }
            return latch.pass(RepFeedback(highestSinceDown > limits.downAngle ? "Up…" : "Sit up"), at: time)

        case .up:
            if angle < limits.downAngle {
                phase = .down
                highestSinceDown = angle
                return latch.pass(RepFeedback("Sit up"), at: time)
            }
            return latch.pass(RepFeedback("Lie all the way back"), at: time)
        }
    }
}
