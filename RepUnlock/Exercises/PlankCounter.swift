import Foundation

/// Times a plank, seen from the side. `reps` is whole seconds held in good form.
///
/// Good form: body close to horizontal, straight from shoulders through hips to ankles
/// (no sagging or piking), and shoulders held up off the floor.
/// The clock pauses whenever form breaks and picks up again when it's fixed.
final class PlankCounter: RepCounter {
    struct Thresholds {
        /// Body line steeper than this isn't a plank.
        var maxTilt = 35.0
        /// Shoulder–hip–ankle angle. 180 is perfectly straight.
        var minStraightness = 150.0
        /// Shoulders must be at least this far above the elbows/hands, as a share of torso length.
        var minShoulderLift = 0.3
        /// Short tracking dropouts that don't stop the clock.
        var trackingGrace = 0.6
        /// Form must be good this long before the clock starts.
        var settleSeconds = 0.5
    }

    private(set) var debugInfo = ""
    let bodyIsHorizontal = true
    private let limits: Thresholds
    private var held = 0.0
    private var goodSince: Double?
    private var lastGoodTime: Double?
    private var lastSeenTime = -Double.infinity
    private var lastFeedback = RepFeedback("Get into a plank, side-on to the camera")
    private var straightSmoother = Smoother(size: 5)

    var reps: Int { Int(held) }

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
        let hip = frame.flatMap { SquatCounter.average(.leftHip, .rightHip, in: $0) }
        let foot = frame.flatMap { SquatCounter.average(.leftAnkle, .rightAnkle, in: $0) }
            ?? frame.flatMap { SquatCounter.average(.leftKnee, .rightKnee, in: $0) }
        let support = frame.flatMap { SquatCounter.average(.leftElbow, .rightElbow, in: $0) }
            ?? frame.flatMap { SquatCounter.average(.leftWrist, .rightWrist, in: $0) }

        guard let shoulder, let hip, let foot else {
            debugInfo = "Can't see: " + (frame == nil ? "person" : "shoulders, hips or feet")
            if time - lastSeenTime < limits.trackingGrace { return keepTiming(at: time) }
            stopTiming()
            return RepFeedback("Make sure your whole body is in view", .warning)
        }
        lastSeenTime = time

        let tilt = Geometry.tiltFromHorizontal(shoulder, foot)
        let straight = straightSmoother.add(Geometry.angle(shoulder, hip, foot))
        let torso = max(Geometry.distance(shoulder, hip), 1)
        let lift = support.map { (shoulder.y - $0.y) / torso }
        debugInfo = String(format: "tilt %.0f° · straight %.0f° · lift %@ · %.1fs",
                           tilt, straight, lift.map { String(format: "%.2f", $0) } ?? "–", held)

        let problem: String? =
            tilt > limits.maxTilt ? "Get down into a plank" :
            (lift.map { $0 < limits.minShoulderLift } ?? false) ? "Push up off the floor" :
            straight < limits.minStraightness ? (hip.y < Geometry.midpoint(shoulder, foot).y ? "Lift your hips" : "Lower your hips") :
            nil

        if let problem {
            stopTiming()
            return RepFeedback(problem, held > 0 ? .warning : .info)
        }
        if goodSince == nil { goodSince = time }
        if time - (goodSince ?? time) >= limits.settleSeconds {
            if let last = lastGoodTime { held += min(time - last, 0.5) }
            lastGoodTime = time
        }
        return RepFeedback("Hold steady", .good)
    }

    /// During a short dropout, the clock keeps running.
    private func keepTiming(at time: TimeInterval) -> RepFeedback {
        if let last = lastGoodTime {
            held += min(time - last, 0.5)
            lastGoodTime = time
        }
        return lastFeedback
    }

    private func stopTiming() {
        goodSince = nil
        lastGoodTime = nil
    }
}
