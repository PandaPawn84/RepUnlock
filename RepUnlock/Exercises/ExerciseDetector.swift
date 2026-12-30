import Foundation

/// Runs every exercise's rep counter at once and works out which exercise you're doing,
/// so a workout starts without picking anything and can switch exercises along the way.
///
/// How it decides:
/// - Every counter watches every frame. A rep from the exercise you're already doing is credited at once.
/// - A rep from a different exercise is held as a candidate. When an exercise has enough held reps
///   close together (3 reps; 2 pull-ups or burpees, which are slow and distinctive; 8 seconds of plank)
///   and the current exercise has gone quiet, it takes over and its held reps are credited.
/// - Sit-ups need bent knees. That keeps push-ups, which also happen lying flat, from counting as sit-ups.
/// - A burpee contains a squat, a plank and often a push-up, so those are ignored while burpees are going.
/// - Squats and lunges look alike, so a split stance (feet far apart front to back, or one knee much
///   lower than the other) decides which one a rep was.
///
/// With a single candidate it behaves like that exercise's own counter.
final class ExerciseDetector {
    /// An exercise that's being recognized: reps seen so far, and how many it takes.
    /// Those reps are all credited once it's recognized.
    struct Recognition: Equatable {
        let exercise: Exercise
        let have: Int
        let need: Int
    }

    let candidates: [Exercise]
    private(set) var current: Exercise?
    /// Credited amount per exercise this workout: reps, or seconds for timed exercises.
    private(set) var amounts: [Exercise: Int] = [:]
    private(set) var feedback = RepFeedback("Start any exercise")
    private(set) var debugInfo = ""

    private var counters: [Exercise: RepCounter] = [:]
    private var lastCounts: [Exercise: Int] = [:]
    private var pending: [Exercise: [TimeInterval]] = [:]
    private var lastCredit: [Exercise: TimeInterval] = [:]
    private var lastEvent: [Exercise: TimeInterval] = [:]
    private var splitSamples: [(time: TimeInterval, split: Bool)] = []
    private var kneeSamples: [(time: TimeInterval, bent: Bool)] = []
    private var lastTilt: Double?
    private var frameIndex = 0
    private var now: TimeInterval = 0

    /// Held reps older than this are forgotten.
    private static let pendingWindow: TimeInterval = 12

    init(candidates: [Exercise] = Exercise.allCases) {
        self.candidates = candidates
        for exercise in candidates {
            counters[exercise] = exercise.makeCounter()
            lastCounts[exercise] = 0
        }
        if candidates.count == 1 { current = candidates[0] }
    }

    var isAutomatic: Bool { candidates.count > 1 }

    /// The amount for the exercise on screen.
    var currentAmount: Int { current.map { amounts[$0] ?? 0 } ?? 0 }

    /// Whether pose detection should also try the picture turned sideways (for floor exercises).
    var wantsSideways: Bool {
        if let current, counters[current]?.bodyIsHorizontal == true { return true }
        if !isAutomatic { return false }
        if let lastTilt { return lastTilt < 55 }
        // Nobody found upright: look sideways every third frame in case you're on the floor.
        return frameIndex % 3 == 0
    }

    /// Reps that take the most to recognize an exercise, for telling people up front.
    static let repsToRecognize = 3

    /// What's being recognized right now, for showing progress. Nil when nothing is, or when
    /// you're still doing the current exercise (other counters pick up stray reps all the time).
    var recognizing: Recognition? {
        guard isAutomatic, let guess = leadingCandidate else { return nil }
        if let current, now - (lastCredit[current] ?? -Double.infinity) < 2 { return nil }
        let need = needed(guess)
        return Recognition(exercise: guess, have: min(pending[guess]?.count ?? 0, need), need: need)
    }

    func process(_ frame: PoseFrame?, at time: TimeInterval) -> RepFeedback {
        frameIndex += 1
        now = time
        if let frame,
           let shoulder = SquatCounter.average(.leftShoulder, .rightShoulder, in: frame),
           let hip = SquatCounter.average(.leftHip, .rightHip, in: frame) {
            lastTilt = Geometry.tiltFromHorizontal(shoulder, hip)
        } else if frame == nil {
            lastTilt = nil
        }
        recordStance(frame, at: time)

        var feedbacks: [Exercise: RepFeedback] = [:]
        for exercise in candidates {
            guard let counter = counters[exercise] else { continue }
            feedbacks[exercise] = counter.process(frame, at: time)
            let count = counter.reps
            let added = count - (lastCounts[exercise] ?? 0)
            lastCounts[exercise] = count
            for _ in 0..<max(added, 0) { handle(exercise, at: time) }
        }

        for exercise in pending.keys {
            pending[exercise]?.removeAll { time - $0 > Self.pendingWindow }
        }
        maybeSwitch(at: time)

        if let current, let own = feedbacks[current] {
            feedback = own
        } else if frame == nil {
            feedback = RepFeedback("Step back so your whole body is in view")
        } else if let guess = leadingCandidate {
            feedback = RepFeedback("Looks like \(guess.displayName.lowercased()). Keep going")
        } else {
            feedback = RepFeedback("Start any exercise")
        }

        let held = pending.filter { !$0.value.isEmpty }
            .map { "\($0.key.rawValue)×\($0.value.count)" }.sorted().joined(separator: " ")
        let own = current.flatMap { counters[$0]?.debugInfo } ?? ""
        debugInfo = isAutomatic ? "[\(current?.rawValue ?? "?")] \(held)  \(own)" : own
        return feedback
    }

    // MARK: - Deciding

    private func handle(_ exercise: Exercise, at time: TimeInterval) {
        if isAutomatic {
            // Squat or lunge: the stance decides. The other counter's rep is ignored.
            if exercise == .squat && recentlySplit(at: time) { return }
            if exercise == .lunge && !recentlySplit(at: time) { return }
            // Sit-ups are done with bent knees; push-ups and planks with straight legs.
            if exercise == .situp && !recentlyBentKnees { return }
            // Parts of a burpee aren't their own exercise while burpees are going.
            if Self.burpeeParts.contains(exercise), current == .burpee,
               let last = lastCredit[.burpee], time - last < 6 { return }
        }
        lastEvent[exercise] = time
        if exercise == current {
            credit(exercise, 1, at: time)
        } else {
            pending[exercise, default: []].append(time)
        }
    }

    private static let burpeeParts: Set<Exercise> = [.pushup, .squat, .lunge, .jumpingJack, .plank, .situp]

    private func needed(_ exercise: Exercise) -> Int {
        if !isAutomatic { return 1 }
        // Same position as a plank, so one real push-up is enough to tell them apart.
        if exercise == .pushup && current == .plank { return 1 }
        switch exercise {
        case .burpee, .pullup: return 2
        case .plank: return 8
        default: return 3
        }
    }

    /// How long the current exercise must go without a rep before another can take over.
    private func quietTime(_ exercise: Exercise) -> TimeInterval {
        switch exercise {
        case .burpee: 6
        case .pullup: 4
        case .plank: 2
        default: 3
        }
    }

    /// The candidate closest to being recognized, as a share of the reps it needs.
    private var leadingCandidate: Exercise? {
        let progress = { (e: Exercise) in Double(self.pending[e]?.count ?? 0) / Double(self.needed(e)) }
        return pending.filter { !$0.value.isEmpty }.keys.max { progress($0) < progress($1) }
    }

    private func maybeSwitch(at time: TimeInterval) {
        let ready = candidates.filter { $0 != current && (pending[$0]?.count ?? 0) >= needed($0) }
        guard !ready.isEmpty else { return }
        // Burpees win ties because they contain the others; then whichever has the most held reps.
        let best = ready.contains(.burpee) ? .burpee
            : ready.max { (pending[$0]?.count ?? 0) < (pending[$1]?.count ?? 0) }!

        if best != .burpee, !(best == .pushup && current == .plank), let current {
            let last = lastCredit[current] ?? -Double.infinity
            guard time - last >= quietTime(current) else { return }
        }
        // A plank only takes over once push-ups have stopped.
        if best == .plank, let pushup = lastEvent[.pushup], time - pushup < 3 { return }

        // Credit only what happened after the previous exercise's last rep, so nothing is counted twice.
        let since = current.flatMap { lastCredit[$0] } ?? -Double.infinity
        let held = pending[best]?.filter { $0 > since }.count ?? 0
        current = best
        pending.removeAll()
        if held > 0 { credit(best, held, at: time) }
    }

    private func credit(_ exercise: Exercise, _ amount: Int, at time: TimeInterval) {
        amounts[exercise, default: 0] += amount
        lastCredit[exercise] = time
    }

    // MARK: - Stance (squat or lunge)

    /// Lunges put one foot well in front of the other, or one knee much lower than the other.
    /// Measured against torso length, which stays the same as you bend.
    static func isSplitStance(_ frame: PoseFrame) -> Bool? {
        guard let shoulder = SquatCounter.average(.leftShoulder, .rightShoulder, in: frame),
              let hip = SquatCounter.average(.leftHip, .rightHip, in: frame) else { return nil }
        let torso = Geometry.distance(shoulder, hip)
        guard torso > 0 else { return nil }
        if let left = frame[.leftAnkle], let right = frame[.rightAnkle] {
            let feetApart = abs(left.x - right.x) / torso
            // Side-on (shoulders overlap), feet a torso-length apart can only be a lunge.
            // Facing the camera, a wide squat stance can look like that, so it takes a much bigger gap.
            let shouldersApart = frame[.leftShoulder].flatMap { l in frame[.rightShoulder].map { abs(l.x - $0.x) / torso } } ?? 0
            if feetApart > (shouldersApart < 0.4 ? 1.0 : 1.6) { return true }
        }
        if let left = frame[.leftKnee], let right = frame[.rightKnee], abs(left.y - right.y) / torso > 0.45 {
            return true
        }
        return frame[.leftAnkle] != nil || frame[.leftKnee] != nil ? false : nil
    }

    private func recordStance(_ frame: PoseFrame?, at time: TimeInterval) {
        if let frame, let split = Self.isSplitStance(frame) {
            splitSamples.append((time, split))
        }
        splitSamples.removeAll { time - $0.time > 1.5 }
        if let frame, let angle = Self.kneeAngle(frame) {
            kneeSamples.append((time, angle < 120))
        }
        kneeSamples.removeAll { time - $0.time > 2 }
    }

    /// Hip–knee–ankle angle, averaged over whichever legs are visible. 180 is a straight leg.
    static func kneeAngle(_ frame: PoseFrame) -> Double? {
        let sides: [(Joint, Joint, Joint)] = [(.leftHip, .leftKnee, .leftAnkle), (.rightHip, .rightKnee, .rightAnkle)]
        let angles = sides.compactMap { hip, knee, ankle -> Double? in
            guard let h = frame[hip], let k = frame[knee], let a = frame[ankle] else { return nil }
            return Geometry.angle(h, k, a)
        }
        return angles.isEmpty ? nil : angles.reduce(0, +) / Double(angles.count)
    }

    private var recentlyBentKnees: Bool {
        guard !kneeSamples.isEmpty else { return false }
        return Double(kneeSamples.filter(\.bent).count) / Double(kneeSamples.count) > 0.5
    }

    private func recentlySplit(at time: TimeInterval) -> Bool {
        guard !splitSamples.isEmpty else { return false }
        let split = splitSamples.filter(\.split).count
        return Double(split) / Double(splitSamples.count) > 0.3
    }
}
