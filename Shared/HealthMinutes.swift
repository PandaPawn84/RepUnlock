import Foundation

/// Minutes for walking and running, read from Apple Health.
/// Only finished thousands of steps and finished miles count.
enum HealthRules {
    static let stepsPerBlock = 1000
    static let minutesPerBlock = 5
    static let minutesPerMile = 10
    static let metersPerMile = 1609.344

    static func minutes(steps: Int, milesRun: Double) -> Int {
        max(0, steps) / stepsPerBlock * minutesPerBlock + wholeMiles(milesRun) * minutesPerMile
    }

    /// The tiny allowance covers rounding when meters are converted to miles.
    static func wholeMiles(_ miles: Double) -> Int { Int((max(0, miles) + 0.000_001).rounded(.down)) }

    /// Total distance run, counting a run once even if several apps saved it
    /// (a watch and Strava, say). Runs that overlap in time are grouped, and the app that
    /// recorded the most distance for the group is used.
    static func metersRun(_ runs: [RunSample]) -> Double {
        var total = 0.0
        var group: [String: Double] = [:]
        var groupEnd = Date.distantPast
        for run in runs.sorted(by: { $0.start < $1.start }) {
            if run.start >= groupEnd {
                total += group.values.max() ?? 0
                group = [:]
            }
            group[run.source, default: 0] += max(0, run.meters)
            groupEnd = max(groupEnd, run.end)
        }
        return total + (group.values.max() ?? 0)
    }
}

/// One recorded run and the app it came from.
struct RunSample: Equatable {
    var source: String
    var start: Date
    var end: Date
    var meters: Double
}
