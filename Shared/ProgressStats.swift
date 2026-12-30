import Foundation

/// Lifetime totals, personal bests and badges, worked out from the saved history plus today.
struct ProgressStats {
    let days: [DayRecord]          // oldest first, today last
    let currentStreak: Int

    init(state: BankState) {
        days = state.history + [state.todayRecord]
        currentStreak = state.streak()
    }

    // MARK: Totals and bests

    func total(_ exercise: Exercise) -> Int { days.reduce(0) { $0 + $1.reps(for: exercise) } }

    /// Reps across all rep exercises (plank time not included).
    var totalReps: Int { days.reduce(0) { $0 + $1.totalReps(excludingTimed: true) } }

    var totalMinutesEarned: Double { days.reduce(0) { $0 + ($1.minutesEarned ?? 0) } }

    var activeDays: Int { days.filter(\.wasActive).count }

    func bestDay(_ exercise: Exercise) -> Int { days.map { $0.reps(for: exercise) }.max() ?? 0 }

    var bestMinutesInADay: Double { days.compactMap(\.minutesEarned).max() ?? 0 }

    var mostKindsInADay: Int { days.map { $0.reps.values.filter { $0 > 0 }.count }.max() ?? 0 }

    /// Longest run of active days ever (protection left on).
    var bestStreak: Int {
        let calendar = Calendar.current
        let good = Set(days.filter { $0.wasActive && !$0.protectionBroken }.map { calendar.startOfDay(for: $0.day) })
        var best = 0
        for day in good {
            let before = calendar.date(byAdding: .day, value: -1, to: day)!
            guard !good.contains(calendar.startOfDay(for: before)) else { continue }
            var length = 0
            var cursor = day
            while good.contains(cursor) {
                length += 1
                cursor = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: cursor)!)
            }
            best = max(best, length)
        }
        return max(best, currentStreak)
    }

    /// The last `count` days ending today, filling in empty days.
    func recentDays(_ count: Int, calendar: Calendar = .current) -> [DayRecord] {
        guard let today = days.last?.day else { return [] }
        let byDay = Dictionary(days.map { (calendar.startOfDay(for: $0.day), $0) }, uniquingKeysWith: { _, new in new })
        return (0..<count).reversed().map { offset in
            let day = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -offset, to: today)!)
            return byDay[day] ?? DayRecord(day: day, reps: [:], usedEmergency: false, protectionBroken: false, minutesEarned: 0)
        }
    }

    // MARK: Badges

    var badges: [Badge] {
        [
            Badge(id: "first", title: "First Rep", detail: "Do your first workout", symbol: "star.fill",
                  progress: min(1, totalReps + total(.plank)), goal: 1),
            Badge(id: "streak3", title: "On a Roll", detail: "3-day streak", symbol: "flame.fill",
                  progress: bestStreak, goal: 3),
            Badge(id: "streak7", title: "Week Warrior", detail: "7-day streak", symbol: "calendar",
                  progress: bestStreak, goal: 7),
            Badge(id: "streak30", title: "Unstoppable", detail: "30-day streak", symbol: "bolt.fill",
                  progress: bestStreak, goal: 30),
            Badge(id: "pushup100", title: "Century", detail: "100 push-ups total", symbol: "figure.strengthtraining.functional",
                  progress: total(.pushup), goal: 100),
            Badge(id: "pushup1000", title: "Push-up Pro", detail: "1,000 push-ups total", symbol: "trophy.fill",
                  progress: total(.pushup), goal: 1000),
            Badge(id: "squat500", title: "Leg Day", detail: "500 squats total", symbol: "figure.cross.training",
                  progress: total(.squat), goal: 500),
            Badge(id: "reps1000", title: "Thousand Club", detail: "1,000 reps total", symbol: "medal.fill",
                  progress: totalReps, goal: 1000),
            Badge(id: "combo", title: "Full Combo", detail: "4 different exercises in one day", symbol: "square.grid.2x2.fill",
                  progress: mostKindsInADay, goal: 4),
            Badge(id: "plank", title: "Rock Solid", detail: "5 minutes of plank in one day", symbol: "figure.pilates",
                  progress: bestDay(.plank), goal: 300),
            Badge(id: "bigday", title: "Big Day", detail: "Earn 60 minutes in one day", symbol: "sun.max.fill",
                  progress: Int(bestMinutesInADay), goal: 60),
            Badge(id: "burpee50", title: "Burpee Beast", detail: "50 burpees total", symbol: "figure.highintensity.intervaltraining",
                  progress: total(.burpee), goal: 50),
        ]
    }
}

struct Badge: Identifiable, Equatable {
    let id: String
    let title: String
    let detail: String
    let symbol: String
    let progress: Int
    let goal: Int

    var earned: Bool { progress >= goal }
    var fraction: Double { min(1, Double(progress) / Double(goal)) }
}

extension DayRecord {
    func totalReps(excludingTimed: Bool) -> Int {
        reps.reduce(0) { sum, entry in
            excludingTimed && Exercise(rawValue: entry.key)?.isTimed == true ? sum : sum + entry.value
        }
    }
}
