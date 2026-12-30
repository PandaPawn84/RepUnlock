import Foundation

/// The fixed rules of the minute bank. Change numbers here to tweak how the app behaves.
enum BankRules {
    /// How long the once-a-day emergency unlock opens every app for.
    static let emergencyMinutes = 5
    /// The smallest and largest daily cap the user can pick (minutes per app).
    static let capRange = 5...600
    static let capStep = 5
    static let defaultCap = 60
    /// How many past days of history to keep.
    static let historyDays = 400
    /// Combo bonus: each extra kind of exercise done today adds this much to everything earned...
    static let comboStep = 0.1
    /// ...up to this many extra kinds (so at most +30%).
    static let comboMaxExtras = 3
    /// Daily goal choices (minutes that must be earned before anything unlocks). 0 = off.
    static let goalRange = 0...120
    static let goalStep = 5
    /// Screen Time can only watch a limited number of schedules, so focus windows are capped.
    static let maxFocusWindows = 5
}

/// A summary of one finished day, kept for streaks and history.
struct DayRecord: Codable, Equatable {
    var day: Date
    var reps: [String: Int]
    var usedEmergency: Bool
    var protectionBroken: Bool
    /// Minutes earned that day, combo bonus included. Missing in data saved by older versions.
    var minutesEarned: Double? = nil
    /// From Apple Health. Missing in older data.
    var steps: Int? = nil
    var milesRun: Double? = nil

    /// Minutes from camera exercises only, leaving out steps and runs.
    var exerciseMinutes: Double {
        max(0, (minutesEarned ?? 0) - Double(HealthRules.minutes(steps: steps ?? 0, milesRun: milesRun ?? 0)))
    }

    var totalReps: Int { reps.values.reduce(0, +) }
    func reps(for exercise: Exercise) -> Int { reps[exercise.rawValue] ?? 0 }
    /// Worked out that day: reps, plank time, or a run of at least a mile. Steps alone don't count.
    var wasActive: Bool { totalReps > 0 || HealthRules.wholeMiles(milesRun ?? 0) > 0 }
}

/// A stretch of time when every blocked app stays locked, even with minutes left
/// (school, bedtime). If `endMinute` is earlier than `startMinute`, it runs past midnight.
struct FocusWindow: Codable, Equatable, Hashable, Identifiable {
    var id = UUID()
    var name = "Focus"
    /// Minutes after midnight.
    var startMinute: Int
    var endMinute: Int
    /// Days it starts on: 1 = Sunday ... 7 = Saturday.
    var weekdays: Set<Int> = Set(1...7)

    var crossesMidnight: Bool { endMinute <= startMinute }

    func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        let parts = calendar.dateComponents([.hour, .minute, .weekday], from: date)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        let weekday = parts.weekday ?? 1
        let yesterday = weekday == 1 ? 7 : weekday - 1
        if !crossesMidnight {
            return weekdays.contains(weekday) && minute >= startMinute && minute < endMinute
        }
        return (weekdays.contains(weekday) && minute >= startMinute)
            || (weekdays.contains(yesterday) && minute < endMinute)
    }

    /// When this window ends, if `date` is inside it.
    func end(after date: Date, calendar: Calendar = .current) -> Date? {
        guard contains(date, calendar: calendar) else { return nil }
        var parts = DateComponents()
        parts.hour = endMinute / 60
        parts.minute = endMinute % 60
        return calendar.nextDate(after: date, matching: parts, matchingPolicy: .nextTime)
    }
}

/// Why a blocked app is locked right now. Shown on the block screen and in the app.
enum LockReason: Equatable {
    case focus(name: String, until: Date?)
    case goal(minutesLeft: Int)
    case capReached
    case debt(minutes: Int)
    case usedUp(minutes: Int)
    case nothingEarned
}

/// Everything the app remembers. Pure data plus rules, with no UI or iOS frameworks,
/// so it can be tested anywhere and shared with the Screen Time extensions.
///
/// How minutes work:
/// - Every rep earns `minutesPerRep` minutes (can be a fraction) for *each* blocked app.
/// - Earned minutes first pay off any debt from an emergency unlock, then count toward today's balance.
/// - Today's balance can't go above the daily cap.
/// - Each app spends its own balance while it's being used.
/// - Everything resets at midnight. Unused minutes are lost.
struct BankState: Codable, Equatable {
    /// Start of the day this state is for.
    var day: Date

    // Today
    var repsToday: [String: Int] = [:]
    var minutesEarnedToday = 0.0
    /// Today's totals from Apple Health.
    var healthSteps = 0
    var healthMiles = 0.0
    /// The part of those totals from before history was cleared, which no longer counts.
    var ignoredSteps = 0
    var ignoredMiles = 0.0
    /// Emergency-unlock debt owed at the start of today, in minutes.
    var debtCarriedIn = 0
    var emergencyUsedToday = false
    var emergencyEndsAt: Date?
    /// Minutes each blocked app has spent today, keyed by app ID.
    var usedMinutes: [String: Int] = [:]
    /// Set if Screen Time access was switched off at some point today. Breaks the streak.
    var protectionBrokenToday = false
    /// Extra minutes for every app today from winning last week's friends leaderboard.
    /// Added on top of the cap and not counted toward the goal or the leaderboard.
    var stakesBonusToday = 0
    /// Start of the last week whose leaderboard result has been applied.
    var lastSettledWeek: Date?

    // Settings
    var dailyCap = BankRules.defaultCap
    /// A raised cap waiting to take effect tomorrow.
    var pendingCap: Int?
    /// Apps (or categories, or websites) being blocked, as `BlockedItem` IDs.
    var blockedAppIDs: [String] = []
    /// Apps the user removed. They stay blocked until tomorrow.
    var pendingRemovals: [String] = []
    /// Stops any app on the phone, RepUnlock included, from being deleted.
    var preventAppDeletion = false
    /// Turning deletion protection off waits until tomorrow.
    var pendingAllowAppDeletion = false
    /// A different cap for each day of the week (index 0 = Sunday), or nil for the same cap every day.
    var capByWeekday: [Int]?
    /// Minutes that must be earned before any app unlocks. 0 = off.
    var goalMinutes = 0
    /// A lower goal waiting until tomorrow.
    var pendingGoalMinutes: Int?
    /// Times when everything stays locked.
    var focusWindows: [FocusWindow] = []
    /// A loosened set of focus windows waiting until tomorrow.
    var pendingFocusWindows: [FocusWindow]?

    var history: [DayRecord] = []

    init(day: Date) {
        self.day = day
    }

    /// Loads saved data, filling in defaults for anything older versions didn't save.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = try c.decode(Date.self, forKey: .day)
        repsToday = try c.decodeIfPresent([String: Int].self, forKey: .repsToday) ?? [:]
        minutesEarnedToday = try c.decodeIfPresent(Double.self, forKey: .minutesEarnedToday) ?? 0
        healthSteps = try c.decodeIfPresent(Int.self, forKey: .healthSteps) ?? 0
        healthMiles = try c.decodeIfPresent(Double.self, forKey: .healthMiles) ?? 0
        ignoredSteps = try c.decodeIfPresent(Int.self, forKey: .ignoredSteps) ?? 0
        ignoredMiles = try c.decodeIfPresent(Double.self, forKey: .ignoredMiles) ?? 0
        debtCarriedIn = try c.decodeIfPresent(Int.self, forKey: .debtCarriedIn) ?? 0
        emergencyUsedToday = try c.decodeIfPresent(Bool.self, forKey: .emergencyUsedToday) ?? false
        emergencyEndsAt = try c.decodeIfPresent(Date.self, forKey: .emergencyEndsAt)
        usedMinutes = try c.decodeIfPresent([String: Int].self, forKey: .usedMinutes) ?? [:]
        protectionBrokenToday = try c.decodeIfPresent(Bool.self, forKey: .protectionBrokenToday) ?? false
        stakesBonusToday = try c.decodeIfPresent(Int.self, forKey: .stakesBonusToday) ?? 0
        lastSettledWeek = try c.decodeIfPresent(Date.self, forKey: .lastSettledWeek)
        dailyCap = try c.decodeIfPresent(Int.self, forKey: .dailyCap) ?? BankRules.defaultCap
        pendingCap = try c.decodeIfPresent(Int.self, forKey: .pendingCap)
        blockedAppIDs = try c.decodeIfPresent([String].self, forKey: .blockedAppIDs) ?? []
        pendingRemovals = try c.decodeIfPresent([String].self, forKey: .pendingRemovals) ?? []
        preventAppDeletion = try c.decodeIfPresent(Bool.self, forKey: .preventAppDeletion) ?? false
        pendingAllowAppDeletion = try c.decodeIfPresent(Bool.self, forKey: .pendingAllowAppDeletion) ?? false
        capByWeekday = try c.decodeIfPresent([Int].self, forKey: .capByWeekday)
        goalMinutes = try c.decodeIfPresent(Int.self, forKey: .goalMinutes) ?? 0
        pendingGoalMinutes = try c.decodeIfPresent(Int.self, forKey: .pendingGoalMinutes)
        focusWindows = try c.decodeIfPresent([FocusWindow].self, forKey: .focusWindows) ?? []
        pendingFocusWindows = try c.decodeIfPresent([FocusWindow].self, forKey: .pendingFocusWindows)
        history = try c.decodeIfPresent([DayRecord].self, forKey: .history) ?? []
    }

    // MARK: - Derived values

    /// How many different exercises were done today.
    var exerciseKindsToday: Int { repsToday.values.filter { $0 > 0 }.count }

    /// 1.0, 1.1, 1.2 or 1.3: the bonus for mixing exercises today.
    var comboMultiplier: Double {
        1 + BankRules.comboStep * Double(min(BankRules.comboMaxExtras, max(0, exerciseKindsToday - 1)))
    }

    var stepsToday: Int { max(0, healthSteps - ignoredSteps) }
    var milesRunToday: Double { max(0, healthMiles - ignoredMiles) }
    /// Minutes from steps and runs. The combo bonus is only for camera exercises.
    var healthMinutesToday: Int { HealthRules.minutes(steps: stepsToday, milesRun: milesRunToday) }

    /// Everything earned today, combo bonus included, before debt and the cap.
    var totalEarnedToday: Double { minutesEarnedToday * comboMultiplier + Double(healthMinutesToday) }

    /// Debt not paid off yet today, in minutes (rounded up).
    var outstandingDebt: Int { Int(max(0, Double(debtCarriedIn) - totalEarnedToday).rounded(.up)) }

    /// Whole minutes earned for every app today, after debt and the cap.
    var cappedEarnedMinutes: Int { min(dailyCap, Int(max(0, totalEarnedToday - Double(debtCarriedIn)).rounded(.down))) }

    /// Whole minutes credited to every app today: earned minutes plus any leaderboard bonus.
    var creditedMinutes: Int { cappedEarnedMinutes + stakesBonusToday }

    var capReached: Bool { cappedEarnedMinutes >= dailyCap }

    /// Reps today, not counting timed exercises (plank seconds).
    var totalRepsToday: Int {
        repsToday.reduce(0) { sum, entry in
            Exercise(rawValue: entry.key)?.isTimed == true ? sum : sum + entry.value
        }
    }

    /// Worked out today: reps, plank time, or a run of at least a mile.
    var activeToday: Bool { todayRecord.wasActive }

    /// The daily goal is off, or today's earnings have reached it.
    var goalMet: Bool { goalMinutes == 0 || totalEarnedToday >= Double(goalMinutes) }

    var goalMinutesLeft: Int { max(0, Int((Double(goalMinutes) - totalEarnedToday).rounded(.up))) }

    /// The focus window running at `now`, if any.
    func activeFocusWindow(at now: Date, calendar: Calendar = .current) -> FocusWindow? {
        focusWindows.first { $0.contains(now, calendar: calendar) }
    }

    /// The largest cap that could apply any day soon (sizes Screen Time's usage tracking).
    var largestCap: Int { max(dailyCap, pendingCap ?? 0, capByWeekday?.max() ?? 0) }

    /// Today as a history record.
    var todayRecord: DayRecord {
        DayRecord(day: day, reps: repsToday, usedEmergency: emergencyUsedToday,
                  protectionBroken: protectionBrokenToday, minutesEarned: totalEarnedToday,
                  steps: stepsToday, milesRun: milesRunToday)
    }

    func reps(for exercise: Exercise) -> Int { repsToday[exercise.rawValue] ?? 0 }

    func remainingMinutes(forApp id: String) -> Int {
        max(0, creditedMinutes - (usedMinutes[id] ?? 0))
    }

    /// The blocked items that should be shielded right now: every one that's out of minutes,
    /// unless an emergency unlock is running.
    /// Focus hours and an unmet daily goal lock everything, even apps with minutes left.
    func itemsToShield(at now: Date) -> [String] {
        if isEmergencyActive(at: now) { return [] }
        if activeFocusWindow(at: now) != nil || !goalMet { return blockedAppIDs }
        return blockedAppIDs.filter { remainingMinutes(forApp: $0) == 0 }
    }

    /// Why an app is locked, for the block screen. Nil if it isn't locked.
    func lockReason(forApp id: String?, at now: Date) -> LockReason? {
        if isEmergencyActive(at: now) { return nil }
        if let window = activeFocusWindow(at: now) {
            return .focus(name: window.name, until: window.end(after: now))
        }
        if !goalMet { return .goal(minutesLeft: goalMinutesLeft) }
        if let id, remainingMinutes(forApp: id) > 0 { return nil }
        if capReached { return .capReached }
        if outstandingDebt > 0 { return .debt(minutes: outstandingDebt) }
        let used = id.flatMap { usedMinutes[$0] } ?? 0
        return used > 0 ? .usedUp(minutes: used) : .nothingEarned
    }

    func isEmergencyActive(at now: Date) -> Bool {
        guard let end = emergencyEndsAt else { return false }
        return now < end
    }

    /// Consecutive days with at least one rep and protection left on.
    /// Today counts once you've done a rep. If you haven't yet, the streak runs through yesterday.
    func streak(calendar: Calendar = .current) -> Int {
        var goodDays = Set(history.filter { $0.wasActive && !$0.protectionBroken }.map(\.day))
        if activeToday && !protectionBrokenToday { goodDays.insert(day) }

        var cursor = day
        if !goodDays.contains(cursor) { cursor = Self.previousDay(cursor, calendar) }
        var count = 0
        while goodDays.contains(cursor) {
            count += 1
            cursor = Self.previousDay(cursor, calendar)
        }
        return count
    }

    private static func previousDay(_ day: Date, _ calendar: Calendar) -> Date {
        calendar.startOfDay(for: calendar.date(byAdding: .day, value: -1, to: day) ?? day)
    }

    // MARK: - Changes

    /// Moves to a new day if midnight has passed: archives today, carries debt, resets balances,
    /// and applies settings changes that were waiting for tomorrow.
    mutating func rollOver(to now: Date, calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        guard today > day else { return }

        history.append(todayRecord)
        if history.count > BankRules.historyDays {
            history.removeFirst(history.count - BankRules.historyDays)
        }

        // Unpaid debt keeps carrying forward, plus today's emergency unlock if one was used.
        debtCarriedIn = outstandingDebt + (emergencyUsedToday ? BankRules.emergencyMinutes : 0)

        day = today
        repsToday = [:]
        minutesEarnedToday = 0
        healthSteps = 0
        healthMiles = 0
        ignoredSteps = 0
        ignoredMiles = 0
        emergencyUsedToday = false
        usedMinutes = [:]
        protectionBrokenToday = false
        stakesBonusToday = 0

        if let pendingCap {
            dailyCap = pendingCap
            self.pendingCap = nil
        }
        if let capByWeekday, capByWeekday.count == 7 {
            dailyCap = capByWeekday[calendar.component(.weekday, from: today) - 1]
        }
        if let pendingGoalMinutes {
            goalMinutes = pendingGoalMinutes
            self.pendingGoalMinutes = nil
        }
        if let pendingFocusWindows {
            focusWindows = pendingFocusWindows
            self.pendingFocusWindows = nil
        }
        blockedAppIDs.removeAll { pendingRemovals.contains($0) }
        pendingRemovals = []
        if pendingAllowAppDeletion {
            preventAppDeletion = false
            pendingAllowAppDeletion = false
        }
    }

    /// Starts the workout record over: past days (streak, badges, charts) and today's reps.
    /// Settings, chosen apps, today's emergency unlock and any debt stay, so clearing never earns time.
    mutating func clearWorkoutHistory() {
        history = []
        repsToday = [:]
        minutesEarnedToday = 0
        // Health still reports the whole day, so remember what to leave out.
        ignoredSteps = healthSteps
        ignoredMiles = healthMiles
    }

    /// Records today's totals from Apple Health. Totals for another day are ignored, and a lower
    /// reading never takes back minutes already earned.
    mutating func noteHealth(steps: Int, milesRun: Double, day readingDay: Date) {
        guard readingDay == day else { return }
        healthSteps = max(healthSteps, steps)
        healthMiles = max(healthMiles, milesRun)
    }

    /// Minutes earned from camera exercises in the week starting `weekStart` (uncapped, combo
    /// included), today too. This is what's shared with friends, so it must never include anything
    /// from Apple Health: Apple doesn't allow health data in iCloud.
    func exerciseMinutes(inWeekStarting weekStart: Date, calendar: Calendar = .current) -> Double {
        let end = calendar.date(byAdding: .day, value: 7, to: weekStart) ?? weekStart
        let inWeek = { (d: Date) in d >= weekStart && d < end }
        let past = history.filter { inWeek($0.day) }.reduce(0) { $0 + $1.exerciseMinutes }
        return past + (inWeek(day) ? todayRecord.exerciseMinutes : 0)
    }

    /// Applies a finished week's leaderboard result once: a bonus for first place, debt for last.
    /// Returns false if that week (or a later one) was already applied.
    @discardableResult
    mutating func applyWeeklyStakes(week: Date, bonus: Int, debt: Int) -> Bool {
        if let lastSettledWeek, week <= lastSettledWeek { return false }
        lastSettledWeek = week
        stakesBonusToday += max(0, bonus)
        debtCarriedIn += max(0, debt)
        return true
    }

    mutating func addReps(_ exercise: Exercise, count: Int) {
        guard count > 0 else { return }
        repsToday[exercise.rawValue, default: 0] += count
        minutesEarnedToday += Double(count) * exercise.minutesPerRep
    }

    private static func clampCap(_ cap: Int) -> Int {
        min(max(cap, BankRules.capRange.lowerBound), BankRules.capRange.upperBound)
    }

    /// Lowering the cap takes effect right away. Raising it waits until tomorrow.
    /// Sets the same cap for every day of the week.
    mutating func setCap(_ newCap: Int) {
        capByWeekday = nil
        let cap = Self.clampCap(newCap)
        if cap <= dailyCap {
            dailyCap = cap
            pendingCap = nil
        } else {
            pendingCap = cap
        }
    }

    /// A different cap for each weekday (index 0 = Sunday). Today's cap follows the usual rule:
    /// lower now, higher tomorrow. Other days simply use their cap when they arrive.
    mutating func setCapSchedule(_ caps: [Int], calendar: Calendar = .current) {
        guard caps.count == 7 else { return }
        let clamped = caps.map(Self.clampCap)
        capByWeekday = clamped
        pendingCap = nil
        let todayCap = clamped[calendar.component(.weekday, from: day) - 1]
        if todayCap < dailyCap { dailyCap = todayCap }
    }

    /// A higher goal is stricter, so it applies now. A lower one (or off) waits until tomorrow.
    mutating func setGoal(_ minutes: Int) {
        let goal = min(max(minutes, BankRules.goalRange.lowerBound), BankRules.goalRange.upperBound)
        if goal >= goalMinutes {
            goalMinutes = goal
            pendingGoalMinutes = nil
        } else {
            pendingGoalMinutes = goal
        }
    }

    /// New focus windows apply right away. Removing or changing existing ones waits until tomorrow
    /// (the old version keeps running today alongside any new ones).
    mutating func setFocusWindows(_ windows: [FocusWindow]) {
        let target = Array(windows.prefix(BankRules.maxFocusWindows))
        let current = pendingFocusWindows ?? focusWindows
        guard target != current else { return }
        let added = target.filter { !focusWindows.contains($0) }
        focusWindows = Array((focusWindows + added).prefix(BankRules.maxFocusWindows * 2))
        pendingFocusWindows = focusWindows == target ? nil : target
    }

    /// The focus windows as they'll be from tomorrow (what the settings screen edits).
    var plannedFocusWindows: [FocusWindow] { pendingFocusWindows ?? focusWindows }

    /// Opens everything for a few minutes, once per day. The minutes are owed tomorrow.
    /// Returns false if it was already used today.
    @discardableResult
    mutating func useEmergencyUnlock(now: Date) -> Bool {
        guard !emergencyUsedToday else { return false }
        emergencyUsedToday = true
        emergencyEndsAt = now.addingTimeInterval(TimeInterval(BankRules.emergencyMinutes * 60))
        return true
    }

    mutating func recordUsage(app id: String, minutes: Int) {
        guard minutes > 0 else { return }
        usedMinutes[id, default: 0] += minutes
    }

    /// Screen Time reports total minutes used today. Never lowers what's already recorded.
    mutating func noteTotalUsage(app id: String, minutes: Int) {
        usedMinutes[id] = max(usedMinutes[id] ?? 0, minutes)
    }

    /// Turning deletion protection on is immediate. Turning it off waits until tomorrow.
    mutating func setPreventAppDeletion(_ on: Bool) {
        if on {
            preventAppDeletion = true
            pendingAllowAppDeletion = false
        } else if preventAppDeletion {
            pendingAllowAppDeletion = true
        }
    }

    /// Adding an app blocks it right away.
    mutating func addApp(_ id: String) {
        pendingRemovals.removeAll { $0 == id }
        if !blockedAppIDs.contains(id) { blockedAppIDs.append(id) }
    }

    /// Removing an app only takes effect tomorrow.
    mutating func removeApp(_ id: String) {
        guard blockedAppIDs.contains(id), !pendingRemovals.contains(id) else { return }
        pendingRemovals.append(id)
    }

    mutating func markProtectionBroken() {
        protectionBrokenToday = true
    }
}
