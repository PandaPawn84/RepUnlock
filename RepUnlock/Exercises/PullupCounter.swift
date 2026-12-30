import Foundation

/// Counts pull-ups with you facing the camera.
///
/// A rep counts only if you:
/// 1. start from a dead hang: both arms straight, hands above your head,
/// 2. pull up until your face is above your hands (chin over the bar),
/// 3. lower all the way back to a dead hang,
/// with your hands staying put on the bar the whole time.
final class PullupCounter: RepCounter {
    /// Tweak these to make counting stricter or looser.
    struct Thresholds {
        /// Elbow angle (both arms) that counts as a dead hang.
        var armsStraight = 150.0
        /// How far above the hands the nose must rise, as a share of arm length.
        /// About 0.05 puts the chin roughly level with the bar.
        var chinMargin = 0.05
        /// In a hang, hands must be at least this far above the shoulders (share of arm length).
        var handsOverhead = 0.5
        /// How far the hands may move during a rep before it's thrown out (share of arm length).
        /// Hands on a bar don't move; someone faking it on the ground has to move them.
        var handDrift = 0.35
        /// The fastest a real rep can be, in seconds.
        var minRepSeconds = 0.6
        /// How long tracking can drop out before the current rep is thrown away.
        var trackingGrace = 0.7
    }

    private enum Phase { case notReady, hanging, pulling, top }

    private(set) var reps = 0
    private(set) var debugInfo = ""
    let bodyIsHorizontal = false
    private let limits: Thresholds
    private var phase = Phase.notReady
    private var hangWristY = 0.0
    private var hangArmLength = 1.0
    private var lastRepTime = -Double.infinity
    private var lastSeenTime = -Double.infinity
    private var lastFeedback = RepFeedback("Get into position")
    private var elbowSmoother = Smoother()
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
        guard let frame, let body = Self.upperBody(in: frame) else {
            if phase != .notReady && time - lastSeenTime < limits.trackingGrace {
                return lastFeedback
            }
            debugInfo = frame == nil ? "Can't see: person" : "Can't see both arms and head"
            reset()
            return latch.pass(RepFeedback("Face the camera — both arms and your head must be in view", .warning), at: time)
        }
        lastSeenTime = time

        let leftElbow = Geometry.angle(body.leftShoulder, body.leftElbow, body.leftWrist)
        let rightElbow = Geometry.angle(body.rightShoulder, body.rightElbow, body.rightWrist)
        // The weaker arm decides: both must straighten for a dead hang.
        let elbows = elbowSmoother.add(min(leftElbow, rightElbow))
        let wristY = (body.leftWrist.y + body.rightWrist.y) / 2
        let shoulderY = (body.leftShoulder.y + body.rightShoulder.y) / 2
        let armLength = (Geometry.distance(body.leftShoulder, body.leftElbow) + Geometry.distance(body.leftElbow, body.leftWrist)
            + Geometry.distance(body.rightShoulder, body.rightElbow) + Geometry.distance(body.rightElbow, body.rightWrist)) / 2
        guard armLength > 0 else { return lastFeedback }

        let overhead = (wristY - shoulderY) / armLength
        let isDeadHang = elbows >= limits.armsStraight && overhead >= limits.handsOverhead
        debugInfo = String(format: "elbows %.0f° · hands up %.2f · chin %+.2f · %@",
                           elbows, overhead, (body.head.y - wristY) / armLength, "\(phase)")

        if overhead < 0.15 {
            reset()
            return latch.pass(RepFeedback("Grab the bar with both hands"), at: time)
        }

        if phase != .notReady && abs(wristY - hangWristY) > limits.handDrift * hangArmLength {
            reset()
            return latch.hold(RepFeedback("Keep your hands on the bar", .warning), at: time)
        }

        let chinOverBar = body.head.y >= wristY + limits.chinMargin * hangArmLength

        switch phase {
        case .notReady:
            if isDeadHang {
                startHang(wristY: wristY, armLength: armLength)
                return latch.pass(RepFeedback("Ready — pull up"), at: time)
            }
            return latch.pass(RepFeedback("Start from a dead hang with straight arms"), at: time)

        case .hanging, .pulling:
            if chinOverBar {
                phase = .top
                return latch.pass(RepFeedback("Now lower all the way down"), at: time)
            }
            if phase == .hanging && elbows < limits.armsStraight - 20 {
                phase = .pulling
            }
            if phase == .pulling && isDeadHang {
                phase = .hanging
                return latch.hold(RepFeedback("Too short — get your chin over the bar", .warning), at: time)
            }
            return latch.pass(RepFeedback(phase == .pulling ? "Higher — chin over the bar" : "Pull up"), at: time)

        case .top:
            guard isDeadHang else {
                return latch.pass(RepFeedback("Lower all the way down"), at: time)
            }
            startHang(wristY: wristY, armLength: armLength)
            guard time - lastRepTime >= limits.minRepSeconds else {
                return latch.pass(RepFeedback("Slow down a little"), at: time)
            }
            reps += 1
            lastRepTime = time
            return latch.hold(RepFeedback("\(reps)", .good), at: time, for: 1)
        }
    }

    private func startHang(wristY: Double, armLength: Double) {
        phase = .hanging
        hangWristY = wristY
        hangArmLength = armLength
    }

    private func reset() {
        phase = .notReady
        elbowSmoother.reset()
    }

    // MARK: - Body points

    struct UpperBody {
        var head: Point2
        var leftShoulder, rightShoulder, leftElbow, rightElbow, leftWrist, rightWrist: Point2
    }

    static func upperBody(in frame: PoseFrame) -> UpperBody? {
        guard let ls = frame[.leftShoulder], let rs = frame[.rightShoulder],
              let le = frame[.leftElbow], let re = frame[.rightElbow],
              let lw = frame[.leftWrist], let rw = frame[.rightWrist],
              let head = headPoint(in: frame) else { return nil }
        return UpperBody(head: head, leftShoulder: ls, rightShoulder: rs,
                         leftElbow: le, rightElbow: re, leftWrist: lw, rightWrist: rw)
    }

    /// The nose, or the middle of the eyes or ears if the nose is hidden.
    private static func headPoint(in frame: PoseFrame) -> Point2? {
        if let nose = frame[.nose] { return nose }
        if let l = frame[.leftEye], let r = frame[.rightEye] { return Geometry.midpoint(l, r) }
        if let l = frame[.leftEar], let r = frame[.rightEar] { return Geometry.midpoint(l, r) }
        return nil
    }
}
