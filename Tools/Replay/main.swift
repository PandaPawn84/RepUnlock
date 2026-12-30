// Replays a workout log (body points saved by the app) through the real rep-counter code.
// Usage, from the project folder:  Tools/replay.sh <log.jsonl> [pushup|pullup|squat|jumpingJack|auto] [-v]
// "auto" runs the automatic exercise detector instead of one counter.
import Foundation

let args = CommandLine.arguments
let path = args[1]
let exercise = Exercise(rawValue: args.count > 2 && !args[2].hasPrefix("-") ? args[2] : "") ??
    Exercise.allCases.first { (path as NSString).lastPathComponent.hasPrefix($0.rawValue) } ?? .pushup
let verbose = args.contains("-v")
let auto = args.contains("auto")
let counter = exercise.makeCounter()
let detector = ExerciseDetector()
var lastAmounts: [Exercise: Int] = [:]
var t0: Double?
var lastMsg = ""
var lastReps = 0
for line in try! String(contentsOfFile: path, encoding: .utf8).split(separator: "\n") {
    let obj = try! JSONSerialization.jsonObject(with: Data(line.utf8)) as! [String: Any]
    let t = obj["t"] as! Double
    if t0 == nil { t0 = t }
    var pts: [Joint: Point2] = [:], conf: [Joint: Double] = [:]
    for (k, v) in obj["p"] as! [String: [Double]] {
        if let j = Joint(rawValue: k) { pts[j] = Point2(x: v[0], y: v[1]); conf[j] = v[2] }
    }
    let frame = pts.isEmpty ? nil : PoseFrame(points: pts, confidence: conf)
    let rt = t - t0!
    if auto {
        let fb = detector.process(frame, at: t)
        for (ex, n) in detector.amounts where n != lastAmounts[ex] {
            print(String(format: "%6.1fs  %@ %d   (app counted %d)", rt, ex.rawValue, n, obj["reps"] as! Int))
            lastAmounts[ex] = n
        }
        if verbose && fb.message != lastMsg {
            print(String(format: "%6.1fs  %@   [%@]", rt, fb.message, detector.debugInfo))
            lastMsg = fb.message
        }
        continue
    }
    let fb = counter.process(frame, at: t)
    if counter.reps != lastReps {
        print(String(format: "%6.1fs  REP %d   (app counted %d)", rt, counter.reps, obj["reps"] as! Int))
        lastReps = counter.reps
    }
    if verbose && fb.message != lastMsg {
        print(String(format: "%6.1fs  %@   [%@]", rt, fb.message, counter.debugInfo))
        lastMsg = fb.message
    }
}
if auto {
    print("Detected: " + detector.amounts.map { "\($0.key.rawValue) \($0.value)" }.sorted().joined(separator: ", "))
} else {
    print("\(exercise.displayName): \(counter.reps) reps")
}
