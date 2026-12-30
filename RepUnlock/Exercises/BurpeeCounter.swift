import Foundation

/// Counts burpees, seen from the side.
///
/// Watches the angle of your body (shoulders to ankles) against the floor.
/// A rep is standing (over 60°) → down in a plank (under 30°) → standing again.
final class BurpeeCounter: RepCounter {
    struct Thresholds {
        var standingAngle = 60.0
        var plankAngle = 30.0
        var minRepSeconds = 1.0
        var trackingGrace = 0.8
    }

    private enum Phase { case notReady, standing, down }

    private(set) var reps = 0
    private(set) var debugInfo = ""
    /// You go from upright to horizontal, so detection tries both ways.
    let bodyIsHorizontal = true
    private let limits: Thresholds
    private var phase = Phase.notReady
    private var repStart = 0.0
    private var lastRepTime = -Double.infinity
    private var lastSeenTime = -Double.infinity
    private var lastFeedback = RepFeedback("Stand sideways to the camera")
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
        let foot = frame.flatMap { SquatCounter.average(.leftAnkle, .rightAnkle, in: $0) }
            ?? frame.flatMap { SquatCounter.average(.leftKnee, .rightKnee, in: $0) }

        guard let shoulder, let foot else {
            debugInfo = "Can't see: " + (frame == nil ? "person" : shoulder == nil ? "shoulders" : "feet")
            if phase != .notReady && time - lastSeenTime < limits.trackingGrace { return lastFeedback }
            phase = .notReady
            return latch.pass(RepFeedback("Step back so your whole body is in view", .warning), at: time)
        }
        lastSeenTime = time

        let raw = Geometry.tiltFromHorizontal(shoulder, foot) * (shoulder.y >= foot.y ? 1 : -1)
        let angle = angleSmoother.add(raw)
        debugInfo = String(format: "body %.0f° · %@", angle, "\(phase)")

        switch phase {
        case .notReady:
            guard angle >= limits.standingAngle else {
                return latch.pass(RepFeedback("Stand up to start"), at: time)
            }
            phase = .standing
            repStart = time
            return latch.pass(RepFeedback("Ready — drop down"), at: time)

        case .standing:
            if angle <= limits.plankAngle {
                phase = .down
                return latch.pass(RepFeedback("Jump back up"), at: time)
            }
            if angle >= limits.standingAngle { repStart = time }
            return latch.pass(RepFeedback("Drop to a plank"), at: time)

        case .down:
            guard angle >= limits.standingAngle else {
                return latch.pass(RepFeedback(angle > limits.plankAngle ? "Up…" : "Jump back up"), at: time)
            }
            phase = .standing
            let started = repStart
            repStart = time
            guard time - started >= limits.minRepSeconds, time - lastRepTime >= limits.minRepSeconds else {
                return latch.pass(RepFeedback("Slow down a little"), at: time)
            }
            reps += 1
            lastRepTime = time
            return latch.hold(RepFeedback("\(reps)", .good), at: time, for: 1)
        }
    }
}
