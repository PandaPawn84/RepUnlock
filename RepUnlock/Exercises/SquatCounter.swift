import Foundation

/// Counts squats, from the side or the front.
///
/// Depth is measured by how far your hips drop toward your ankles, compared with standing up.
/// That's just a height difference, so it works whichever way you face the camera.
///
/// A rep counts only if you:
/// 1. start standing tall,
/// 2. lower until your hips are about level with your knees,
/// 3. stand all the way back up,
/// with your chest up (shoulders above hips) the whole time.
final class SquatCounter: RepCounter {
    /// Tweak these to make counting stricter or looser.
    struct Thresholds {
        /// How low you must go: hip height at the bottom, as a share of hip height when standing.
        /// About 0.5 is thighs parallel to the floor. Lower is stricter.
        var bottomDepth = 0.6
        /// How far back up counts as standing again, as a share of standing hip height.
        var topReturn = 0.9
        /// A dip below this that doesn't reach `bottomDepth` is "too shallow".
        var shallowDip = 0.82
        /// Shoulders must stay at least this far above the hips, as a share of standing hip height.
        var chestUp = 0.25
        /// The fastest a real rep can be, in seconds.
        var minRepSeconds = 0.6
        /// How long tracking can drop out before the current rep is thrown away.
        var trackingGrace = 0.7
        /// How far the feet may move and still count as planted, as a share of standing hip height.
        var feetTolerance = 0.25

        /// Split-squat style lunges: the back knee drops toward the floor, feet stay planted.
        static let lunge = Thresholds(bottomDepth: 0.7, topReturn: 0.9, shallowDip: 0.86, chestUp: 0.25,
                                      minRepSeconds: 0.7, trackingGrace: 0.7, feetTolerance: 0.35)
    }

    /// What the coach says. Lunges reuse this counter with different words.
    struct Wording {
        var ready = "Ready — squat down"
        var goDown = "Squat down"
        var tooShallow = "Too shallow — hips down to your knees"
        var position = "Stand facing or sideways to the camera"

        static let lunge = Wording(ready: "Ready — lunge down", goDown: "Lunge down",
                                   tooShallow: "Too shallow — back knee toward the floor",
                                   position: "Stand sideways to the camera, one foot forward")
    }

    private enum Phase { case notReady, top, bottom }

    private(set) var reps = 0
    private(set) var debugInfo = ""
    let bodyIsHorizontal = false
    private let limits: Thresholds
    private let words: Wording
    private var phase = Phase.notReady
    private var standingHeight = 0.0
    private var lowestSinceTop = 1.0
    private var repStartTime = 0.0
    private var foldedFrames = 0
    private var lastRepTime = -Double.infinity
    private var lastSeenTime = -Double.infinity
    private var lastFeedback = RepFeedback("Get into position")
    private var feet = PointAnchor()
    private var hipSmoother = Smoother(size: 5)
    private var latch = FeedbackLatch()

    init(thresholds: Thresholds = Thresholds(), wording: Wording = Wording()) {
        limits = thresholds
        words = wording
    }

    func process(_ frame: PoseFrame?, at time: TimeInterval) -> RepFeedback {
        let feedback = evaluate(frame, at: time)
        lastFeedback = feedback
        return feedback
    }

    private func evaluate(_ frame: PoseFrame?, at time: TimeInterval) -> RepFeedback {
        let hip = frame.flatMap { Self.average(.leftHip, .rightHip, in: $0) }
        let shoulder = frame.flatMap { Self.average(.leftShoulder, .rightShoulder, in: $0) }
        let ankle = frame.flatMap { Self.average(.leftAnkle, .rightAnkle, in: $0) }
        let anchoredAnkle = feet.update(with: ankle, tolerance: max(standingHeight, 100) * limits.feetTolerance)

        guard let hip, let shoulder, let foot = anchoredAnkle else {
            var missing: [String] = []
            if frame == nil { missing = ["person"] } else {
                if hip == nil { missing.append("hips") }
                if shoulder == nil { missing.append("shoulders") }
                if anchoredAnkle == nil { missing.append("feet") }
            }
            debugInfo = "Can't see: " + missing.joined(separator: ", ")
            if phase != .notReady && time - lastSeenTime < limits.trackingGrace { return lastFeedback }
            reset()
            return latch.pass(RepFeedback("Step back so your whole body is in view", .warning), at: time)
        }
        lastSeenTime = time

        let height = hipSmoother.add(hip.y - foot.y)
        let depth = standingHeight > 0 ? height / standingHeight : 1
        let chest = standingHeight > 0 ? (shoulder.y - hip.y) / standingHeight : 1
        debugInfo = String(format: "depth %.2f · chest %.2f · %@", depth, chest, "\(phase)")

        guard height > 0, shoulder.y > hip.y else {
            reset()
            return latch.pass(RepFeedback(words.position), at: time)
        }

        let folded = chest < limits.chestUp
        if folded && phase != .notReady { foldedFrames += 1 }
        let repIsClean = foldedFrames < 3

        switch phase {
        case .notReady:
            // Stand still for a moment so we can measure your standing height.
            standingHeight = max(standingHeight * 0.9, height)
            startFromTop(height: height, at: time)
            return latch.pass(RepFeedback(words.ready), at: time)

        case .top:
            if depth > 1 { standingHeight = height }
            let depthNow = height / standingHeight
            lowestSinceTop = min(lowestSinceTop, depthNow)
            if folded {
                return latch.pass(RepFeedback("Keep your chest up", .warning), at: time)
            }
            if depthNow <= limits.bottomDepth {
                phase = .bottom
                return latch.pass(RepFeedback("Stand up"), at: time)
            }
            if depthNow >= limits.topReturn && lowestSinceTop < limits.shallowDip {
                startFromTop(height: height, at: time)
                return latch.hold(RepFeedback(words.tooShallow, .warning), at: time)
            }
            if depthNow >= limits.topReturn && lowestSinceTop >= limits.topReturn {
                // Still standing: the rep starts when you begin lowering.
                repStartTime = time
                foldedFrames = 0
            }
            return latch.pass(RepFeedback(lowestSinceTop < 0.9 ? "Lower…" : words.goDown), at: time)

        case .bottom:
            guard depth >= limits.topReturn else {
                return latch.pass(RepFeedback(folded ? "Keep your chest up" : "Stand all the way up",
                                              folded ? .warning : .info), at: time)
            }
            let startedAt = repStartTime
            startFromTop(height: height, at: time)
            guard repIsClean else {
                return latch.hold(RepFeedback("That one didn't count — keep your chest up", .warning), at: time)
            }
            guard time - startedAt >= limits.minRepSeconds, time - lastRepTime >= limits.minRepSeconds else {
                return latch.pass(RepFeedback("Slow down a little"), at: time)
            }
            reps += 1
            lastRepTime = time
            return latch.hold(RepFeedback("\(reps)", .good), at: time, for: 1)
        }
    }

    private func startFromTop(height: Double, at time: TimeInterval) {
        phase = .top
        lowestSinceTop = 1
        repStartTime = time
        foldedFrames = 0
    }

    private func reset() {
        phase = .notReady
        standingHeight = 0
        hipSmoother.reset()
    }

    /// Midpoint of a left/right pair, or whichever one is visible.
    static func average(_ a: Joint, _ b: Joint, in frame: PoseFrame) -> Point2? {
        switch (frame[a], frame[b]) {
        case let (pa?, pb?): return Geometry.midpoint(pa, pb)
        case let (pa?, nil): return pa
        case let (nil, pb?): return pb
        case (nil, nil): return nil
        }
    }
}
