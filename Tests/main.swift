// Tests for the rep counters and the minute bank, using made-up body poses.
// Run from the project folder:  Tools/run_tests.sh
import Foundation

var failures = 0
func check(_ cond: Bool, _ msg: String) {
    if cond { print("PASS  \(msg)") } else { print("FAIL  \(msg)"); failures += 1 }
}

func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

/// Elbow (or knee) point at distance `len` from both ends, bent toward `side` (+1/-1).
func joint(_ s: Point2, _ w: Point2, len: Double, side: Double) -> Point2 {
    let mx = (s.x + w.x) / 2, my = (s.y + w.y) / 2
    let dx = w.x - s.x, dy = w.y - s.y
    let d = hypot(dx, dy)
    let h = d >= 2 * len ? 0 : sqrt(len * len - (d / 2) * (d / 2))
    return Point2(x: mx - dy / d * h * side, y: my + dx / d * h * side)
}

func frame(_ pts: [Joint: Point2]) -> PoseFrame {
    PoseFrame(points: pts, confidence: pts.mapValues { _ in 0.9 })
}

/// Runs a counter through `t` values: hold, go 0→1→0, hold. `make` builds the pose for a t.
func cycle(_ c: RepCounter, time: inout Double, step: Double = 0.05, hold: Int = 3, steps: Int = 10,
           _ make: (Double) -> PoseFrame?) {
    for _ in 0..<hold { time += step; _ = c.process(make(0), at: time) }
    for i in 0...steps { time += step; _ = c.process(make(Double(i) / Double(steps)), at: time) }
    for i in stride(from: steps, through: 0, by: -1) { time += step; _ = c.process(make(Double(i) / Double(steps)), at: time) }
    for _ in 0..<hold { time += step; _ = c.process(make(0), at: time) }
}

// MARK: Push-ups (side view)

/// t: 0 = top, 1 = bottom. sag: how much hips drop.
func pushFrame(_ t: Double, sag: Double = 0) -> PoseFrame {
    let wrist = Point2(x: 100, y: 0)
    let shoulder = Point2(x: 100, y: lerp(60, 15, t))
    let ankle = Point2(x: 300, y: lerp(48, 8, t))
    let hip = Point2(x: 200, y: (shoulder.y + ankle.y) / 2 - sag)
    return frame([.leftShoulder: shoulder, .leftElbow: joint(shoulder, wrist, len: 30, side: 1),
                  .leftWrist: wrist, .leftHip: hip, .leftAnkle: ankle])
}

do {
    var t = 0.0
    let c = PushupCounter()
    for _ in 0..<5 { t += 0.05; _ = c.process(pushFrame(0), at: t) }
    for _ in 0..<3 { cycle(c, time: &t) { pushFrame($0) } }
    check(c.reps == 3, "push-ups: 3 full reps counted (got \(c.reps))")
    for _ in 0..<2 { cycle(c, time: &t) { pushFrame($0 * 0.2) } }
    check(c.reps == 3, "push-ups: half reps rejected (got \(c.reps))")
    cycle(c, time: &t) { pushFrame($0, sag: 60 * $0) }
    check(c.reps == 3, "push-ups: sagging-hip rep rejected (got \(c.reps))")
    cycle(c, time: &t) { pushFrame($0) }
    check(c.reps == 4, "push-ups: clean rep after bad ones counts (got \(c.reps))")
    for i in 0..<40 {
        t += 0.05
        let bend = Double(i % 20) / 20
        let s = Point2(x: 100, y: 150), w = Point2(x: 100, y: lerp(90, 140, bend))
        _ = c.process(frame([.leftShoulder: s, .leftElbow: joint(s, w, len: 30, side: 1), .leftWrist: w,
                             .leftHip: Point2(x: 100, y: 90), .leftAnkle: Point2(x: 100, y: 0)]), at: t)
    }
    check(c.reps == 4, "push-ups: standing arm bends ignored (got \(c.reps))")

    let c2 = PushupCounter()
    var t2 = 0.0
    for _ in 0..<5 { t2 += 0.05; _ = c2.process(pushFrame(0), at: t2) }
    var n = 0
    cycle(c2, time: &t2) { v in n += 1; return n == 8 || n == 20 ? nil : pushFrame(v) }
    check(c2.reps == 1, "push-ups: single dropped frames tolerated (got \(c2.reps))")

    // No ankles visible: knee stands in. Arm on the left, hip on the right (mixed sides).
    let c3 = PushupCounter()
    var t3 = 0.0
    func strip(_ f: PoseFrame) -> PoseFrame {
        var f = f
        let ankle = f.points[.leftAnkle]!, hip = f.points[.leftHip]!
        f.points[.leftAnkle] = nil; f.confidence[.leftAnkle] = nil
        f.points[.leftHip] = nil; f.confidence[.leftHip] = nil
        f.points[.rightHip] = hip; f.confidence[.rightHip] = 0.8
        f.points[.rightKnee] = Geometry.midpoint(hip, ankle); f.confidence[.rightKnee] = 0.7
        return f
    }
    for _ in 0..<5 { t3 += 0.05; _ = c3.process(strip(pushFrame(0)), at: t3) }
    for _ in 0..<3 { cycle(c3, time: &t3) { strip(pushFrame($0)) } }
    check(c3.reps == 3, "push-ups: counts with knees instead of ankles, mixed sides (got \(c3.reps))")
}

// MARK: Pull-ups (front view)

/// t: 0 = dead hang, 1 = top. wristShift moves the hands (cheating).
func pullFrame(_ t: Double, top: Double = 1, wristShift: Double = 0) -> PoseFrame {
    let lift = t * top
    let lw = Point2(x: 80, y: 200 - wristShift), rw = Point2(x: 120, y: 200 - wristShift)
    let sy = lerp(140, 185, lift) - wristShift
    let ls = Point2(x: 85, y: sy), rs = Point2(x: 115, y: sy)
    return frame([.leftShoulder: ls, .rightShoulder: rs,
                  .leftElbow: joint(ls, lw, len: 30, side: -1), .rightElbow: joint(rs, rw, len: 30, side: 1),
                  .leftWrist: lw, .rightWrist: rw, .nose: Point2(x: 100, y: sy + lerp(15, 22, lift))])
}

do {
    var t = 0.0
    let c = PullupCounter()
    for _ in 0..<5 { t += 0.05; _ = c.process(pullFrame(0), at: t) }
    for _ in 0..<3 { cycle(c, time: &t, step: 0.06, steps: 12) { pullFrame($0) } }
    check(c.reps == 3, "pull-ups: 3 full reps counted (got \(c.reps))")
    for _ in 0..<2 { cycle(c, time: &t, step: 0.06, steps: 12) { pullFrame($0, top: 0.6) } }
    check(c.reps == 3, "pull-ups: chin-below-bar reps rejected (got \(c.reps))")
    cycle(c, time: &t, step: 0.06, steps: 12) { pullFrame($0, wristShift: 40 * $0) }
    check(c.reps == 3, "pull-ups: moving hands rejected (got \(c.reps))")
    for _ in 0..<5 { t += 0.05; _ = c.process(pullFrame(0), at: t) }
    cycle(c, time: &t, step: 0.06, steps: 12) { pullFrame($0) }
    check(c.reps == 4, "pull-ups: clean rep after bad ones counts (got \(c.reps))")
}

// MARK: Squats (front view; side view uses the same heights)

/// t: 0 = standing, 1 = bottom. depth: how far the hips drop (1 = thighs parallel).
func squatFrame(_ t: Double, depth: Double = 1, leanForward: Double = 0) -> PoseFrame {
    let ankleY = 0.0, standingHip = 100.0
    let hipY = lerp(standingHip, 45, t * depth)
    let kneeY = 50.0
    let shoulderY = hipY + lerp(70, 70 - 60 * leanForward, t)
    var pts: [Joint: Point2] = [:]
    for (side, x) in [(-1.0, 90.0), (1.0, 110.0)] {
        let left = side < 0
        pts[left ? .leftAnkle : .rightAnkle] = Point2(x: x, y: ankleY)
        pts[left ? .leftKnee : .rightKnee] = Point2(x: x + side * 10 * t, y: kneeY)
        pts[left ? .leftHip : .rightHip] = Point2(x: x, y: hipY)
        pts[left ? .leftShoulder : .rightShoulder] = Point2(x: x + side * 5, y: shoulderY)
    }
    return frame(pts)
}

do {
    var t = 0.0
    let c = SquatCounter()
    for _ in 0..<5 { t += 0.05; _ = c.process(squatFrame(0), at: t) }
    for _ in 0..<3 { cycle(c, time: &t, step: 0.06, steps: 12) { squatFrame($0) } }
    check(c.reps == 3, "squats: 3 full reps counted (got \(c.reps))")
    for _ in 0..<2 { cycle(c, time: &t, step: 0.06, steps: 12) { squatFrame($0, depth: 0.5) } }
    check(c.reps == 3, "squats: half squats rejected (got \(c.reps))")
    cycle(c, time: &t, step: 0.06, steps: 12) { squatFrame($0, leanForward: 1) }
    check(c.reps == 3, "squats: folded-over rep rejected (got \(c.reps))")
    cycle(c, time: &t, step: 0.06, steps: 12) { squatFrame($0) }
    check(c.reps == 4, "squats: clean rep after bad ones counts (got \(c.reps))")
    cycle(c, time: &t, step: 0.01, hold: 1, steps: 6) { squatFrame($0) }
    check(c.reps == 4, "squats: impossibly fast bounce ignored (got \(c.reps))")
}

// MARK: Jumping jacks (front view)

/// arms/legs: 0 = closed, 1 = fully open.
func jackFrame(arms: Double, legs: Double) -> PoseFrame {
    let ls = Point2(x: 80, y: 150), rs = Point2(x: 120, y: 150)
    let handY = lerp(90, 200, arms), handSpread = lerp(10, 25, arms)
    let footSpread = lerp(10, 40, legs)
    return frame([.leftShoulder: ls, .rightShoulder: rs,
                  .leftWrist: Point2(x: 80 - handSpread, y: handY), .rightWrist: Point2(x: 120 + handSpread, y: handY),
                  .leftHip: Point2(x: 90, y: 90), .rightHip: Point2(x: 110, y: 90),
                  .leftAnkle: Point2(x: 100 - footSpread, y: 0), .rightAnkle: Point2(x: 100 + footSpread, y: 0)])
}

do {
    var t = 0.0
    let c = JumpingJackCounter()
    for _ in 0..<4 { cycle(c, time: &t, step: 0.04, hold: 2, steps: 6) { jackFrame(arms: $0, legs: $0) } }
    check(c.reps == 4, "jumping jacks: 4 full reps counted (got \(c.reps))")
    for _ in 0..<2 { cycle(c, time: &t, step: 0.04, hold: 2, steps: 6) { jackFrame(arms: $0, legs: 0) } }
    check(c.reps == 4, "jumping jacks: arms-only reps rejected (got \(c.reps))")
    for _ in 0..<2 { cycle(c, time: &t, step: 0.04, hold: 2, steps: 6) { jackFrame(arms: $0 * 0.4, legs: $0) } }
    check(c.reps == 4, "jumping jacks: half-raised arms rejected (got \(c.reps))")
    cycle(c, time: &t, step: 0.04, hold: 2, steps: 6) { jackFrame(arms: $0, legs: $0) }
    check(c.reps == 5, "jumping jacks: clean rep after bad ones counts (got \(c.reps))")
}

// MARK: Lunges (side view, feet staggered)

func lungeFrame(_ t: Double, depth: Double = 1) -> PoseFrame {
    let hipY = lerp(95, 50, t * depth)
    return frame([.leftAnkle: Point2(x: 60, y: 0), .rightAnkle: Point2(x: 140, y: 6),
                  .leftKnee: Point2(x: 70, y: 45), .rightKnee: Point2(x: 125, y: lerp(48, 10, t * depth)),
                  .leftHip: Point2(x: 100, y: hipY), .rightHip: Point2(x: 102, y: hipY),
                  .leftShoulder: Point2(x: 100, y: hipY + 70), .rightShoulder: Point2(x: 102, y: hipY + 70)])
}

do {
    var t = 0.0
    let c = SquatCounter(thresholds: .lunge, wording: .lunge)
    for _ in 0..<5 { t += 0.05; _ = c.process(lungeFrame(0), at: t) }
    for _ in 0..<3 { cycle(c, time: &t, step: 0.06, steps: 12) { lungeFrame($0) } }
    check(c.reps == 3, "lunges: 3 full reps counted (got \(c.reps))")
    for _ in 0..<2 { cycle(c, time: &t, step: 0.06, steps: 12) { lungeFrame($0, depth: 0.5) } }
    check(c.reps == 3, "lunges: shallow lunges rejected (got \(c.reps))")
    cycle(c, time: &t, step: 0.06, steps: 12) { lungeFrame($0) }
    check(c.reps == 4, "lunges: clean rep after shallow ones counts (got \(c.reps))")
}

// MARK: Sit-ups (side view, lying)

/// t: 0 = lying back, 1 = sitting up. height: how far up you come.
func situpFrame(_ t: Double, height: Double = 1) -> PoseFrame {
    let angle = lerp(8, 80, t * height) * .pi / 180
    let hip = Point2(x: 100, y: 20)
    return frame([.leftHip: hip, .leftShoulder: Point2(x: 100 - 60 * cos(angle), y: 20 + 60 * sin(angle)),
                  .leftKnee: Point2(x: 150, y: 55), .leftAnkle: Point2(x: 190, y: 20)])
}

do {
    var t = 0.0
    let c = SitupCounter()
    for _ in 0..<3 { cycle(c, time: &t, step: 0.06, steps: 12) { situpFrame($0) } }
    check(c.reps == 3, "sit-ups: 3 full reps counted (got \(c.reps))")
    for _ in 0..<2 { cycle(c, time: &t, step: 0.06, steps: 12) { situpFrame($0, height: 0.6) } }
    check(c.reps == 3, "sit-ups: half sit-ups rejected (got \(c.reps))")
    cycle(c, time: &t, step: 0.06, steps: 12) { situpFrame($0) }
    check(c.reps == 4, "sit-ups: clean rep after bad ones counts (got \(c.reps))")
}

// MARK: Burpees (side view)

/// t: 0 = standing, 1 = plank on the floor.
func burpeeFrame(_ t: Double) -> PoseFrame {
    let angle = lerp(85, 12, t) * .pi / 180
    let foot = Point2(x: 100, y: 0)
    let shoulder = Point2(x: 100 + 150 * cos(angle), y: 150 * sin(angle))
    return frame([.leftAnkle: foot, .leftShoulder: shoulder, .leftHip: Geometry.midpoint(foot, shoulder)])
}

do {
    var t = 0.0
    let c = BurpeeCounter()
    for _ in 0..<3 { cycle(c, time: &t, step: 0.06, steps: 12) { burpeeFrame($0) } }
    check(c.reps == 3, "burpees: 3 full reps counted (got \(c.reps))")
    for _ in 0..<2 { cycle(c, time: &t, step: 0.06, steps: 12) { burpeeFrame($0 * 0.5) } }
    check(c.reps == 3, "burpees: half-way squats rejected (got \(c.reps))")
    cycle(c, time: &t, step: 0.06, steps: 12) { burpeeFrame($0) }
    check(c.reps == 4, "burpees: clean rep after bad ones counts (got \(c.reps))")
}

// MARK: Plank (side view)

func plankFrame(sag: Double = 0, lift: Double = 35) -> PoseFrame {
    frame([.leftShoulder: Point2(x: 50, y: 40), .leftElbow: Point2(x: 50, y: 40 - lift),
           .leftHip: Point2(x: 130, y: 30 - sag), .leftAnkle: Point2(x: 210, y: 20)])
}

do {
    var t = 0.0
    let c = PlankCounter()
    for _ in 0..<200 { t += 0.05; _ = c.process(plankFrame(), at: t) }   // 10 s
    check((9...10).contains(c.reps), "plank: 10 s of good form ≈ 9–10 s counted (got \(c.reps))")
    let before = c.reps
    for _ in 0..<60 { t += 0.05; _ = c.process(plankFrame(sag: 40), at: t) }
    check(c.reps == before, "plank: sagging hips stop the clock (got \(c.reps))")
    for _ in 0..<60 { t += 0.05; _ = c.process(plankFrame(lift: 2), at: t) }
    check(c.reps == before, "plank: lying on the floor doesn't count (got \(c.reps))")
    for _ in 0..<3 { t += 0.05; _ = c.process(nil, at: t) }
    for _ in 0..<80 { t += 0.05; _ = c.process(plankFrame(), at: t) }
    check(c.reps >= before + 3, "plank: clock resumes when form is back (got \(c.reps))")
}

// MARK: Clearing history

do {
    var s = BankState(day: Calendar.current.startOfDay(for: .now))
    s.history = [DayRecord(day: .distantPast, reps: ["pushup": 20], usedEmergency: false, protectionBroken: false)]
    s.addReps(.pushup, count: 10)
    s.debtCarriedIn = 5
    s.blockedAppIDs = ["a"]
    s.dailyCap = 90
    s.clearWorkoutHistory()
    check(s.history.isEmpty && s.repsToday.isEmpty && s.creditedMinutes == 0, "clear history: past days and today's reps gone")
    check(s.debtCarriedIn == 5 && s.blockedAppIDs == ["a"] && s.dailyCap == 90, "clear history: debt, apps and cap kept")
}

// MARK: Steps and runs

do {
    check(HealthRules.minutes(steps: 999, milesRun: 0.99) == 0, "health: unfinished thousand and mile earn nothing")
    check(HealthRules.minutes(steps: 2500, milesRun: 2.4) == 30, "health: 2,500 steps + 2.4 miles = 10 + 20 min")
    check(HealthRules.wholeMiles(1609.344 / HealthRules.metersPerMile) == 1, "health: exactly one mile counts")

    let t0 = Date(timeIntervalSince1970: 1_000_000)
    func run(_ source: String, _ from: Double, _ to: Double, _ meters: Double) -> RunSample {
        RunSample(source: source, start: t0.addingTimeInterval(from * 60), end: t0.addingTimeInterval(to * 60), meters: meters)
    }
    check(HealthRules.metersRun([run("Watch", 0, 30, 5000), run("Strava", 1, 30, 4950)]) == 5000,
          "health: the same run from two apps counts once")
    check(HealthRules.metersRun([run("Watch", 0, 60, 8000), run("Strava", 0, 28, 4000), run("Strava", 30, 60, 4000)]) == 8000,
          "health: one long run split in two by another app counts once")
    check(HealthRules.metersRun([run("Strava", 0, 30, 5000), run("Nike", 60, 90, 3000)]) == 8000,
          "health: separate runs add up")

    let today = Calendar.current.startOfDay(for: .now)
    var s = BankState(day: today)
    s.noteHealth(steps: 3200, milesRun: 1.5, day: today)
    s.noteHealth(steps: 3200, milesRun: 1.5, day: today)
    check(s.creditedMinutes == 25, "health: syncing twice doesn't pay twice (got \(s.creditedMinutes))")
    s.noteHealth(steps: 9000, milesRun: 9, day: today.addingTimeInterval(-86400))
    s.noteHealth(steps: 10, milesRun: 0, day: today)
    check(s.creditedMinutes == 25, "health: another day's or a lower reading changes nothing")
    s.addReps(.pushup, count: 10); s.addReps(.squat, count: 10)
    check(abs(s.totalEarnedToday - 41.5) < 0.001, "health: combo bonus only applies to reps (got \(s.totalEarnedToday))")
    s.noteHealth(steps: 50_000, milesRun: 5, day: today)
    check(s.creditedMinutes == s.dailyCap, "health: the daily cap still applies")
    s.clearWorkoutHistory()
    s.noteHealth(steps: 51_000, milesRun: 5, day: today)
    check(s.creditedMinutes == 5, "health: after clearing, only new steps count (got \(s.creditedMinutes))")
    let saved = try! JSONDecoder().decode(BankState.self, from: JSONEncoder().encode(s))
    check(saved == s, "health: saves and loads")

    var walker = BankState(day: today)
    walker.noteHealth(steps: 12_000, milesRun: 0, day: today)
    check(!walker.activeToday, "health: steps alone don't keep a streak")
    walker.noteHealth(steps: 12_000, milesRun: 1.2, day: today)
    check(walker.activeToday && walker.streak() == 1, "health: a mile run does")
    walker.rollOver(to: today.addingTimeInterval(86400 * 1.5))
    check(walker.creditedMinutes == 0 && walker.history.last?.milesRun == 1.2, "health: midnight archives and resets")
}

// MARK: Automatic exercise detection

/// Like `cycle`, but for the detector.
func dcycle(_ d: ExerciseDetector, time: inout Double, step: Double = 0.06, hold: Int = 3, steps: Int = 12,
            _ make: (Double) -> PoseFrame?) {
    for _ in 0..<hold { time += step; _ = d.process(make(0), at: time) }
    for i in 0...steps { time += step; _ = d.process(make(Double(i) / Double(steps)), at: time) }
    for i in stride(from: steps, through: 0, by: -1) { time += step; _ = d.process(make(Double(i) / Double(steps)), at: time) }
    for _ in 0..<hold { time += step; _ = d.process(make(0), at: time) }
}

func others(_ d: ExerciseDetector, except keep: Set<Exercise>) -> Int {
    d.amounts.filter { !keep.contains($0.key) }.values.reduce(0, +)
}

do {
    var t = 0.0
    let d = ExerciseDetector()
    for _ in 0..<5 { t += 0.05; _ = d.process(squatFrame(0), at: t) }
    for _ in 0..<5 { dcycle(d, time: &t) { squatFrame($0) } }
    check(d.current == .squat, "detector: squats recognized (got \(String(describing: d.current)))")
    check(d.amounts[.squat] == 5, "detector: all 5 squats credited, including the first ones (got \(d.amounts[.squat] ?? 0))")
    check(others(d, except: [.squat]) == 0, "detector: squats aren't also counted as anything else (got \(d.amounts))")

    // Switch to sit-ups mid-workout.
    for _ in 0..<40 { t += 0.05; _ = d.process(situpFrame(0), at: t) }
    for _ in 0..<4 { dcycle(d, time: &t) { situpFrame($0) } }
    check(d.current == .situp, "detector: switches to sit-ups mid-workout (got \(String(describing: d.current)))")
    check(d.amounts[.situp] == 4, "detector: all 4 sit-ups credited (got \(d.amounts[.situp] ?? 0))")
    check(d.amounts[.squat] == 5, "detector: earlier squats are kept (got \(d.amounts[.squat] ?? 0))")
}

do {
    var t = 0.0
    let d = ExerciseDetector()
    check(d.recognizing == nil, "detector: nothing being recognized before any reps")
    for _ in 0..<5 { t += 0.05; _ = d.process(squatFrame(0), at: t) }
    for _ in 0..<2 { dcycle(d, time: &t) { squatFrame($0) } }
    check(d.recognizing == .init(exercise: .squat, have: 2, need: 3),
          "detector: shows squats 2 of 3 while recognizing (got \(String(describing: d.recognizing)))")
    dcycle(d, time: &t) { squatFrame($0) }
    check(d.recognizing == nil && d.amounts[.squat] == 3, "detector: progress clears once recognized, all 3 credited (got \(d.amounts))")
}

do {
    var t = 0.0
    let d = ExerciseDetector()
    for _ in 0..<5 { t += 0.05; _ = d.process(lungeFrame(0), at: t) }
    for _ in 0..<4 { dcycle(d, time: &t) { lungeFrame($0) } }
    check(d.current == .lunge, "detector: a split stance means lunges, not squats (got \(String(describing: d.current)))")
    check(d.amounts[.lunge] == 4 && d.amounts[.squat] == nil, "detector: 4 lunges, no squats (got \(d.amounts))")
}

do {
    var t = 0.0
    let d = ExerciseDetector()
    for _ in 0..<5 { t += 0.05; _ = d.process(pushFrame(0), at: t) }
    for _ in 0..<4 { dcycle(d, time: &t, step: 0.05, steps: 10) { pushFrame($0) } }
    check(d.amounts[.pushup] == 4, "detector: 4 push-ups credited (got \(d.amounts[.pushup] ?? 0))")
    check(d.amounts[.situp] == nil, "detector: push-ups (straight legs) aren't sit-ups (got \(d.amounts))")
}

do {
    var t = 0.0
    let d = ExerciseDetector(candidates: [.squat])
    for _ in 0..<5 { t += 0.05; _ = d.process(squatFrame(0), at: t) }
    dcycle(d, time: &t) { squatFrame($0) }
    check(d.currentAmount == 1, "detector: with one exercise picked, the first rep counts right away (got \(d.currentAmount))")
}

// MARK: Bank

do {
    let cal = Calendar.current
    let day1 = cal.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))
    let noon1 = day1.addingTimeInterval(12 * 3600)
    var s = BankState(day: day1)
    s.dailyCap = 20
    s.addReps(.pushup, count: 15)
    check(s.creditedMinutes == 15, "bank: 15 reps = 15 min")
    s.addReps(.pullup, count: 10)
    check(s.creditedMinutes == 20 && s.capReached, "bank: capped at 20")
    s.addApp("insta"); s.addApp("tiktok")
    s.recordUsage(app: "insta", minutes: 12)
    check(s.remainingMinutes(forApp: "insta") == 8 && s.remainingMinutes(forApp: "tiktok") == 20, "bank: each app has its own balance")
    s.setCap(30)
    check(s.dailyCap == 20 && s.pendingCap == 30, "bank: raising cap waits for tomorrow")
    s.removeApp("tiktok")
    check(s.blockedAppIDs.contains("tiktok"), "bank: removed app stays blocked today")
    check(s.useEmergencyUnlock(now: noon1) && !s.useEmergencyUnlock(now: noon1), "bank: emergency once per day")
    check(s.isEmergencyActive(at: noon1.addingTimeInterval(200)) && !s.isEmergencyActive(at: noon1.addingTimeInterval(301)), "bank: emergency lasts 5 min")
    s.setPreventAppDeletion(true)
    s.setPreventAppDeletion(false)
    check(s.preventAppDeletion && s.pendingAllowAppDeletion, "bank: turning off deletion protection waits for tomorrow")

    let day2 = cal.date(byAdding: .day, value: 1, to: day1)!
    s.rollOver(to: day2.addingTimeInterval(3600))
    check(s.creditedMinutes == 0 && s.usedMinutes.isEmpty, "bank: midnight reset")
    check(s.dailyCap == 30 && s.pendingCap == nil, "bank: raised cap applied next day")
    check(!s.blockedAppIDs.contains("tiktok"), "bank: removal applied next day")
    check(!s.preventAppDeletion, "bank: deletion protection off next day")
    check(s.debtCarriedIn == 5, "bank: emergency creates 5 min debt")
    s.addReps(.pushup, count: 3)
    check(s.creditedMinutes == 0 && s.outstandingDebt == 2, "bank: reps pay debt first")
    s.addReps(.pushup, count: 4)
    check(s.creditedMinutes == 2 && s.outstandingDebt == 0, "bank: then earn time")
    s.addReps(.squat, count: 3)
    // 7 + 1.5 min, x1.1 combo for 2 kinds = 9.35, minus 5 debt = 4.35.
    check(s.creditedMinutes == 4, "bank: half-minute squats plus 2-exercise combo bonus (got \(s.creditedMinutes))")
    s.addReps(.jumpingJack, count: 2)
    // 7 + 1.5 + 0.5 = 9, x1.2 for 3 kinds = 10.8, minus 5 = 5.8.
    check(s.creditedMinutes == 5 && s.comboMultiplier == 1.2, "bank: 3 kinds = +20% (got \(s.creditedMinutes))")
    s.setCap(10)
    check(s.dailyCap == 10, "bank: lowering cap is immediate")
    check(s.streak() == 2, "bank: 2-day streak (got \(s.streak()))")

    // Shields: out-of-minutes apps only, nothing during an emergency.
    var sh = BankState(day: day1)
    sh.addApp("a"); sh.addApp("b")
    sh.addReps(.pushup, count: 5)
    sh.noteTotalUsage(app: "a", minutes: 5)
    sh.noteTotalUsage(app: "a", minutes: 3)
    check(sh.usedMinutes["a"] == 5, "bank: usage reports never lower recorded usage")
    check(sh.itemsToShield(at: noon1) == ["a"], "bank: only the app that's out of minutes is shielded")
    sh.useEmergencyUnlock(now: noon1)
    check(sh.itemsToShield(at: noon1.addingTimeInterval(60)).isEmpty, "bank: emergency lifts every shield")
    check(sh.itemsToShield(at: noon1.addingTimeInterval(400)) == ["a"], "bank: shields return after the emergency")

    var u = BankState(day: day1)
    u.addReps(.pushup, count: 1)
    u.useEmergencyUnlock(now: noon1)
    u.rollOver(to: day2)
    u.rollOver(to: cal.date(byAdding: .day, value: 2, to: day2)!)
    check(u.debtCarriedIn == 5, "bank: unpaid debt carries over (got \(u.debtCarriedIn))")
    check(u.streak() == 0, "bank: missed day breaks streak")


    // Combo bonus tops out at +30%.
    var combo = BankState(day: day1)
    for e in [Exercise.pushup, .pullup, .squat, .jumpingJack, .lunge] { combo.addReps(e, count: 1) }
    check(abs(combo.comboMultiplier - 1.3) < 0.0001, "bank: combo bonus capped at +30%")

    // Daily goal: everything locked until reached. Raising is immediate, lowering waits.
    var g = BankState(day: day1)
    g.addApp("a")
    g.setGoal(10)
    g.addReps(.pushup, count: 4)
    check(g.itemsToShield(at: noon1) == ["a"] && g.goalMinutesLeft == 6, "goal: apps locked until goal met, even with minutes")
    check(g.lockReason(forApp: "a", at: noon1) == .goal(minutesLeft: 6), "goal: block screen explains the goal")
    g.addReps(.pushup, count: 6)
    check(g.goalMet && g.itemsToShield(at: noon1).isEmpty, "goal: unlocks once met")
    g.setGoal(5)
    check(g.goalMinutes == 10 && g.pendingGoalMinutes == 5, "goal: lowering waits until tomorrow")
    g.setGoal(20)
    check(g.goalMinutes == 20 && g.pendingGoalMinutes == nil, "goal: raising is immediate")
    g.setGoal(0)
    g.rollOver(to: day2)
    check(g.goalMinutes == 0, "goal: turning off applies tomorrow")

    // Focus hours: everything locked inside the window, emergency still works.
    let night = FocusWindow(name: "Bedtime", startMinute: 22 * 60, endMinute: 7 * 60)
    check(night.contains(day1.addingTimeInterval(23 * 3600)) && night.contains(day1.addingTimeInterval(6 * 3600))
          && !night.contains(noon1), "focus: overnight window covers 10pm–7am only")
    var f = BankState(day: day1)
    f.addApp("a")
    f.addReps(.pushup, count: 30)
    let late = day1.addingTimeInterval(23 * 3600)
    f.setFocusWindows([night])
    check(f.focusWindows == [night] && f.pendingFocusWindows == nil, "focus: adding a window is immediate")
    check(f.itemsToShield(at: late) == ["a"] && f.itemsToShield(at: noon1).isEmpty, "focus: locks apps with minutes left, only during the window")
    if case .focus(let name, let until)? = f.lockReason(forApp: "a", at: late) {
        check(name == "Bedtime" && until == day2.addingTimeInterval(7 * 3600), "focus: block screen shows when focus ends")
    } else { check(false, "focus: block screen shows focus reason") }
    f.useEmergencyUnlock(now: late)
    check(f.itemsToShield(at: late.addingTimeInterval(60)).isEmpty, "focus: emergency unlock still works")
    f.setFocusWindows([])
    check(f.focusWindows == [night] && f.pendingFocusWindows == [], "focus: removing a window waits until tomorrow")
    f.rollOver(to: day2.addingTimeInterval(8 * 3600))
    check(f.focusWindows.isEmpty, "focus: removal applied next day")

    // Per-day caps.
    var w = BankState(day: day1)
    let todayIndex = cal.component(.weekday, from: day1) - 1
    let tomorrowIndex = cal.component(.weekday, from: day2) - 1
    var caps = Array(repeating: 60, count: 7)
    caps[todayIndex] = 30
    caps[tomorrowIndex] = 120
    w.setCapSchedule(caps)
    check(w.dailyCap == 30, "day caps: lower cap for today applies now")
    w.rollOver(to: day2)
    check(w.dailyCap == 120, "day caps: tomorrow uses its own cap")
    check(w.largestCap == 120, "day caps: usage tracking covers the biggest cap")

    // History and badges.
    var hst = BankState(day: day1)
    hst.addReps(.pushup, count: 60)
    hst.addReps(.squat, count: 10)
    hst.rollOver(to: day2)
    hst.addReps(.pushup, count: 50)
    let stats = ProgressStats(state: hst)
    check(stats.total(.pushup) == 110 && stats.bestDay(.pushup) == 60, "stats: totals and best day")
    check(stats.badges.first { $0.id == "pushup100" }?.earned == true, "stats: Century badge earned at 100 push-ups")
    check(stats.badges.first { $0.id == "streak3" }?.earned == false && stats.bestStreak == 2, "stats: streak badge not yet earned")
    check(abs((hst.history.last?.minutesEarned ?? 0) - 71.5) < 0.01, "stats: history keeps minutes earned with combo")
    check(stats.recentDays(7).count == 7 && stats.recentDays(7).last?.reps(for: .pushup) == 50, "stats: last 7 days filled in")

    // Plank seconds aren't counted as reps.
    var pk = BankState(day: day1)
    pk.addReps(.plank, count: 90)
    check(pk.totalRepsToday == 0 && pk.creditedMinutes == 3 && pk.activeToday, "plank: 90 s = 3 min, not counted as reps")

    let data = try! JSONEncoder().encode(s)
    check((try? JSONDecoder().decode(BankState.self, from: data)) == s, "bank: saves and loads")

    // Data saved by the earlier version (whole-number minutes, no deletion settings) still loads.
    let old = #"{"day":817621200,"repsToday":{"pushup":7},"minutesEarnedToday":7,"debtCarriedIn":0,"emergencyUsedToday":false,"usedMinutes":{},"protectionBrokenToday":false,"dailyCap":60,"blockedAppIDs":[],"pendingRemovals":[],"history":[]}"#
    let loaded = try? JSONDecoder().decode(BankState.self, from: Data(old.utf8))
    check(loaded?.creditedMinutes == 7 && loaded?.preventAppDeletion == false, "bank: older saved data still loads")
}

// MARK: - Friends leaderboard

do {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/New_York")!
    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }
    // Sunday Dec 20 2026 belongs to the week starting Monday Dec 14.
    let week = CompetitionWeek.start(of: date(2026, 12, 20), calendar: cal)
    check(CompetitionWeek.id(week, calendar: cal) == "2026-12-14", "week: Sunday belongs to the Monday before (got \(CompetitionWeek.id(week, calendar: cal)))")
    check(CompetitionWeek.start(of: date(2026, 12, 21, 0), calendar: cal) > week, "week: Monday midnight starts a new week")
    check(CompetitionWeek.id(CompetitionWeek.previous(week, calendar: cal), calendar: cal) == "2026-12-07", "week: previous week")

    // Weekly total: past days this week plus today, uncapped; last week's days don't count.
    var s = BankState(day: cal.startOfDay(for: date(2026, 12, 16)))
    s.dailyCap = 10
    s.history = [
        DayRecord(day: cal.startOfDay(for: date(2026, 12, 13)), reps: [:], usedEmergency: false, protectionBroken: false, minutesEarned: 50),
        DayRecord(day: cal.startOfDay(for: date(2026, 12, 14)), reps: [:], usedEmergency: false, protectionBroken: false, minutesEarned: 30),
        DayRecord(day: cal.startOfDay(for: date(2026, 12, 15)), reps: [:], usedEmergency: false, protectionBroken: false, minutesEarned: 20.5),
    ]
    s.addReps(.pushup, count: 25)
    let total = s.exerciseMinutes(inWeekStarting: week, calendar: cal)
    check(abs(total - 75.5) < 0.001, "week: total counts past the cap and skips last week (got \(total))")

    // Apple Health minutes never reach the leaderboard, for today or past days.
    var h = BankState(day: cal.startOfDay(for: date(2026, 12, 16)))
    h.addReps(.pushup, count: 12)
    h.noteHealth(steps: 3400, milesRun: 1.2, day: h.day)
    check(h.totalEarnedToday == 37 && h.exerciseMinutes(inWeekStarting: week, calendar: cal) == 12, "week: today's steps and runs left out")
    h.rollOver(to: date(2026, 12, 17), calendar: cal)
    check(h.exerciseMinutes(inWeekStarting: week, calendar: cal) == 12, "week: past days' steps and runs left out")
    h.noteHealth(steps: 9000, milesRun: 0, day: h.day)
    check(h.exerciseMinutes(inWeekStarting: week, calendar: cal) == 12, "week: a steps-only day adds nothing")

    // Stakes: first gets a bonus on top of the cap, last gets debt, each only once.
    check(s.creditedMinutes == 10, "stakes: capped before the bonus")
    check(s.applyWeeklyStakes(week: week, bonus: 10, debt: 0), "stakes: first time applies")
    check(s.creditedMinutes == 20 && s.capReached, "stakes: bonus goes above the cap (got \(s.creditedMinutes))")
    check(!s.applyWeeklyStakes(week: week, bonus: 10, debt: 0) && s.creditedMinutes == 20, "stakes: same week can't pay twice")
    check(abs(s.exerciseMinutes(inWeekStarting: week, calendar: cal) - 75.5) < 0.001, "stakes: bonus isn't counted on the leaderboard")
    s.rollOver(to: date(2026, 12, 17), calendar: cal)
    check(s.stakesBonusToday == 0, "stakes: bonus lasts one day")

    var loser = BankState(day: cal.startOfDay(for: date(2026, 12, 21)))
    loser.applyWeeklyStakes(week: week, bonus: 0, debt: 5)
    loser.addReps(.pushup, count: 3)
    check(loser.creditedMinutes == 0 && loser.outstandingDebt == 2, "stakes: last place owes 5 minutes")

    let data = try! JSONEncoder().encode(s)
    let back = try! JSONDecoder().decode(BankState.self, from: data)
    check(back.lastSettledWeek == week, "stakes: settled week is saved")

    // Outcomes.
    func st(_ id: String, _ m: Int, me: Bool = false) -> Standing { Standing(id: id, name: id, minutes: m, isMe: me) }
    check(Leaderboard.outcome([st("me", 90, me: true), st("a", 40), st("b", 10)]) == .won, "outcome: most minutes wins")
    check(Leaderboard.outcome([st("me", 5, me: true), st("a", 40), st("b", 10)]) == .last, "outcome: fewest is last")
    check(Leaderboard.outcome([st("me", 20, me: true), st("a", 40), st("b", 10)]) == .neither, "outcome: middle is neither")
    check(Leaderboard.outcome([st("me", 90, me: true), st("a", 40)]) == .neither, "outcome: needs 3 people")
    check(Leaderboard.outcome([st("me", 90, me: true), st("a", 40), st("b", 0)]) == .neither, "outcome: inactive friends don't count")
    check(Leaderboard.outcome([st("me", 0, me: true), st("a", 40), st("b", 10)]) == .last, "outcome: doing nothing still counts you as last")
    check(Leaderboard.outcome([st("me", 40, me: true), st("a", 40), st("b", 10)]) == .won, "outcome: tie for first both win")
    check(Leaderboard.outcome([st("me", 30, me: true), st("a", 30), st("b", 30)]) == .neither, "outcome: everyone tied, no stakes")
    let ranks = Leaderboard.ranked([st("b", 10), st("a", 40), st("c", 40)]).map(\.rank)
    check(ranks == [1, 1, 3], "ranked: ties share a place (got \(ranks))")

    check(CompetitionRules.normalizeCode("ac0-4qp") == nil && CompetitionRules.normalizeCode("ac7 4qx") == "AC74QX", "codes: typed codes are cleaned up")
    check(CompetitionRules.makeInviteCode().count == 6, "codes: six characters")
}

print(failures == 0 ? "\nALL PASSED" : "\n\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
