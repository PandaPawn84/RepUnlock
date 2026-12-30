import Foundation

/// Counts push-ups from a side view.
///
/// Depth is measured by how far your shoulders drop toward your hands. Your hands stay put on
/// the floor, so their position is averaged over time, which keeps a single bad wrist detection
/// from throwing things off.
///
/// A rep counts only if you:
/// 1. start at the top with arms straight,
/// 2. lower until your shoulders are about halfway to your hands (elbows at roughly 90°),
/// 3. push back up to the top,
/// with your body in a straight, roughly horizontal line the whole time.
final class PushupCounter: RepCounter {
    /// Tweak these to make counting stricter or looser.
    struct Thresholds {
        /// Elbow angle that counts as "arms straight" at the top.
        var armsStraight = 150.0
        /// How low you must go: shoulder height at the bottom, as a share of shoulder height at the top.
        /// 0.55 is about elbows at 90°. Lower is stricter (0.2 is chest on the floor).
        var bottomDepth = 0.55
        /// How far back up counts as the top again, as a share of the top height.
        var topReturn = 0.85
        /// A dip below this share of the top height that doesn't reach `bottomDepth` is "too shallow".
        var shallowDip = 0.8
        /// Shoulder–hip–ankle angle that counts as a straight body (180° is perfectly straight).
        var bodyStraight = 145.0
        /// How long your body can be out of line during a rep before it doesn't count, in seconds.
        var bodyBentGrace = 0.3
        /// How far the body may tilt from horizontal before it's not a push-up position.
        var maxBodyTilt = 45.0
        /// At the top, shoulders must be this far above the hands, as a share of arm length.
        /// Stops someone lying on the floor and just bending their arms.
        var shoulderLift = 0.55
        /// The fastest a real rep can be, in seconds.
        var minRepSeconds = 0.6
        /// How long tracking can drop out before the current rep is thrown away.
        var trackingGrace = 0.7
    }

    private enum Phase { case notReady, top, bottom }

    private(set) var reps = 0
    private(set) var debugInfo = ""
    let bodyIsHorizontal = true
    private let limits: Thresholds
    private var phase = Phase.notReady
    private var topHeight = 0.0
    private var lowestSinceTop = 1.0
    private var bentSeconds = 0.0
    private var repStartTime = 0.0
    private var lastRepTime = -Double.infinity
    private var lastSeenTime = -Double.infinity
    private var lastFrameTime = -Double.infinity
    private var lastFeedback = RepFeedback("Get into position")
    private var hands = PointAnchor()
    private var heightSmoother = Smoother(size: 5)
    private var elbowSmoother = Smoother(size: 5)
    private var bodySmoother = Smoother(size: 5)
    private var latch = FeedbackLatch()

    init(thresholds: Thresholds = Thresholds()) {
        limits = thresholds
    }

    func process(_ frame: PoseFrame?, at time: TimeInterval) -> RepFeedback {
        let feedback = evaluate(frame, at: time)
        lastFeedback = feedback
        lastFrameTime = time
        return feedback
    }

    private func evaluate(_ frame: PoseFrame?, at time: TimeInterval) -> RepFeedback {
        let frameGap = min(0.2, max(0, time - lastFrameTime))
        let found: (side: Side?, missing: [String]) = frame.map { Self.bodyPoints(in: $0, hands: &hands) } ?? (nil, ["person"])
        guard let side = found.side else {
            debugInfo = "Can't see: " + found.missing.joined(separator: ", ")
            if phase != .notReady && time - lastSeenTime < limits.trackingGrace {
                return lastFeedback
            }
            reset()
            return latch.pass(RepFeedback("Turn sideways to the camera with your whole body in view", .warning), at: time)
        }
        lastSeenTime = time

        let elbow = elbowSmoother.add(Geometry.angle(side.shoulder, side.elbow, side.hand))
        let body = bodySmoother.add(Geometry.angle(side.shoulder, side.hip, side.foot))
        let tilt = Geometry.tiltFromHorizontal(side.shoulder, side.foot)
        let height = heightSmoother.add(side.shoulder.y - side.hand.y)
        let armLength = Geometry.distance(side.shoulder, side.elbow) + Geometry.distance(side.elbow, side.hand)
        let lift = armLength > 0 ? height / armLength : 0
        let depth = topHeight > 0 ? height / topHeight : 1
        let bodyStraight = body >= limits.bodyStraight

        debugInfo = String(format: "depth %.2f · elbow %.0f° · body %.0f°%@ · tilt %.0f° · %@",
                           depth, elbow, body, side.usesKnee ? " (knee)" : "", tilt, "\(phase)")

        if tilt > limits.maxBodyTilt {
            reset()
            return latch.pass(RepFeedback("Get into push-up position"), at: time)
        }

        if !bodyStraight && phase != .notReady { bentSeconds += frameGap }
        let repIsClean = bentSeconds <= limits.bodyBentGrace
        let straightenUp = RepFeedback("Keep your body in a straight line", .warning)

        switch phase {
        case .notReady:
            if elbow >= limits.armsStraight && lift >= limits.shoulderLift && bodyStraight {
                startFromTop(height: height, at: time)
                return latch.pass(RepFeedback("Ready — lower yourself down"), at: time)
            }
            return latch.pass(bodyStraight ? RepFeedback("Start at the top with straight arms") : straightenUp, at: time)

        case .top:
            // Your top position can drift a little between reps, so follow it upward.
            if depth > 1 { topHeight = height }
            let depthNow = topHeight > 0 ? height / topHeight : 1
            lowestSinceTop = min(lowestSinceTop, depthNow)
            if depthNow <= limits.bottomDepth {
                phase = .bottom
                return latch.pass(repIsClean ? RepFeedback("Push up") : straightenUp, at: time)
            }
            // Went partway down and came back up without reaching the bottom.
            if depthNow >= limits.topReturn && lowestSinceTop < limits.shallowDip {
                startFromTop(height: height, at: time)
                return latch.hold(RepFeedback("Too shallow — go lower", .warning), at: time)
            }
            if depthNow >= limits.topReturn && lowestSinceTop >= limits.topReturn {
                // Still resting at the top: the rep timer starts when you begin lowering.
                repStartTime = time
                bentSeconds = 0
            }
            if !repIsClean { return latch.pass(straightenUp, at: time) }
            return latch.pass(RepFeedback(lowestSinceTop < 0.9 ? "Lower…" : "Lower yourself down"), at: time)

        case .bottom:
            guard depth >= limits.topReturn, elbow >= limits.armsStraight - 15 else {
                return latch.pass(repIsClean ? RepFeedback("Push all the way up") : straightenUp, at: time)
            }
            let startedAt = repStartTime
            startFromTop(height: height, at: time)
            guard repIsClean else {
                return latch.hold(RepFeedback("That one didn't count — keep your body straight", .warning), at: time)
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
        topHeight = height
        lowestSinceTop = 1
        bentSeconds = 0
        repStartTime = time
    }

    private func reset() {
        phase = .notReady
        topHeight = 0
        heightSmoother.reset()
        elbowSmoother.reset()
        bodySmoother.reset()
    }

    // MARK: - Picking body points

    struct Side {
        var shoulder, elbow, hip: Point2
        /// Where the hands are on the floor (averaged over time).
        var hand: Point2
        /// Ankle, or knee if the ankle can't be seen.
        var foot: Point2
        var usesKnee: Bool
    }

    /// The arm comes from whichever side the camera sees most clearly. From the side, left and
    /// right hips and ankles line up almost exactly, so those use whichever one is visible.
    static func bodyPoints(in frame: PoseFrame, hands: inout PointAnchor) -> (side: Side?, missing: [String]) {
        let arms: [[Joint]] = [[.leftShoulder, .leftElbow], [.rightShoulder, .rightElbow]]
        let arm = arms
            .filter { $0.allSatisfy { frame[$0] != nil } }
            .max { frame.score($0) < frame.score($1) }
        let hip = clearest(.leftHip, .rightHip, in: frame)
        let ankle = clearest(.leftAnkle, .rightAnkle, in: frame)
        let knee = clearest(.leftKnee, .rightKnee, in: frame)

        var hand: Point2?
        if let arm {
            let shoulder = frame[arm[0]]!, elbow = frame[arm[1]]!
            let wrist = clearest(.leftWrist, .rightWrist, in: frame)
            // Your hands stay put during push-ups. A wrist detected far from where they've been
            // (Vision sometimes puts it on your face) is ignored.
            hand = hands.update(with: wrist, tolerance: 0.8 * Geometry.distance(shoulder, elbow))
        }

        var missing: [String] = []
        if arm == nil {
            if clearest(.leftShoulder, .rightShoulder, in: frame) == nil { missing.append("shoulder") }
            if clearest(.leftElbow, .rightElbow, in: frame) == nil { missing.append("elbow") }
            if missing.isEmpty { missing.append("whole arm") }
        } else if hand == nil {
            missing.append("wrist")
        }
        if hip == nil { missing.append("hip") }
        if ankle == nil && knee == nil { missing.append("feet") }

        guard let arm, let hand, let hip, let foot = ankle ?? knee else { return (nil, missing) }
        return (Side(shoulder: frame[arm[0]]!, elbow: frame[arm[1]]!, hip: hip, hand: hand,
                     foot: foot, usesKnee: ankle == nil), [])
    }

    private static func clearest(_ a: Joint, _ b: Joint, in frame: PoseFrame) -> Point2? {
        switch (frame[a], frame[b]) {
        case let (pa?, pb?): return (frame.confidence[a] ?? 0) >= (frame.confidence[b] ?? 0) ? pa : pb
        case let (pa?, nil): return pa
        case let (nil, pb?): return pb
        case (nil, nil): return nil
        }
    }
}
