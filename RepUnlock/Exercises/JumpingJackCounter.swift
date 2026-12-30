import Foundation

/// Counts jumping jacks, facing the camera.
///
/// A rep counts when you go from closed (arms down, feet together) to open
/// (hands above your head, feet wide) and back to closed.
/// Both arms and legs must open for the rep to count.
final class JumpingJackCounter: RepCounter {
    /// Tweak these to make counting stricter or looser.
    struct Thresholds {
        /// Hands count as "up" when both wrists are this far above the shoulders,
        /// as a share of shoulder width.
        var handsUp = 0.6
        /// Hands count as "down" when both wrists are below the shoulders.
        var handsDown = 0.0
        /// Feet count as "wide" when the ankles are this many shoulder-widths apart.
        var feetWide = 1.3
        /// Feet count as "together" when the ankles are within this many shoulder-widths.
        var feetTogether = 1.0
        /// The fastest a real rep can be, in seconds.
        var minRepSeconds = 0.4
        /// How long tracking can drop out before the current rep is thrown away.
        var trackingGrace = 0.7
    }

    private enum Phase { case notReady, closed, open }

    private(set) var reps = 0
    private(set) var debugInfo = ""
    let bodyIsHorizontal = false
    private let limits: Thresholds
    private var phase = Phase.notReady
    private var lastRepTime = -Double.infinity
    private var lastSeenTime = -Double.infinity
    private var lastFeedback = RepFeedback("Get into position")
    private var handsSmoother = Smoother(size: 3)
    private var feetSmoother = Smoother(size: 3)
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
        guard let frame,
              let ls = frame[.leftShoulder], let rs = frame[.rightShoulder],
              let lw = frame[.leftWrist], let rw = frame[.rightWrist],
              let la = frame[.leftAnkle], let ra = frame[.rightAnkle] else {
            debugInfo = frame == nil ? "Can't see: person" : "Can't see both hands and both feet"
            if phase != .notReady && time - lastSeenTime < limits.trackingGrace { return lastFeedback }
            reset()
            return latch.pass(RepFeedback("Face the camera with your whole body in view", .warning), at: time)
        }
        lastSeenTime = time

        let shoulderWidth = Geometry.distance(ls, rs)
        guard shoulderWidth > 0 else { return lastFeedback }
        let shoulderY = (ls.y + rs.y) / 2
        // The lower hand decides: both must go up.
        let hands = handsSmoother.add((min(lw.y, rw.y) - shoulderY) / shoulderWidth)
        let feet = feetSmoother.add(abs(la.x - ra.x) / shoulderWidth)
        debugInfo = String(format: "hands %+.2f · feet %.2f · %@", hands, feet, "\(phase)")

        let isClosed = hands <= limits.handsDown && feet <= limits.feetTogether
        let isOpen = hands >= limits.handsUp && feet >= limits.feetWide

        switch phase {
        case .notReady:
            if isClosed {
                phase = .closed
                return latch.pass(RepFeedback("Ready — jump"), at: time)
            }
            return latch.pass(RepFeedback("Stand with feet together and arms down"), at: time)

        case .closed:
            if isOpen {
                phase = .open
                return latch.pass(RepFeedback("Back in"), at: time)
            }
            if hands >= limits.handsUp && feet < limits.feetWide {
                return latch.pass(RepFeedback("Jump your feet wider", .warning), at: time)
            }
            if feet >= limits.feetWide && hands < limits.handsUp {
                return latch.pass(RepFeedback("Hands all the way over your head", .warning), at: time)
            }
            return latch.pass(RepFeedback("Jump"), at: time)

        case .open:
            guard isClosed else { return latch.pass(RepFeedback("Back in"), at: time) }
            phase = .closed
            guard time - lastRepTime >= limits.minRepSeconds else {
                return latch.pass(RepFeedback("Jump"), at: time)
            }
            reps += 1
            lastRepTime = time
            return latch.hold(RepFeedback("\(reps)", .good), at: time, for: 0.6)
        }
    }

    private func reset() {
        phase = .notReady
        handsSmoother.reset()
        feetSmoother.reset()
    }
}
