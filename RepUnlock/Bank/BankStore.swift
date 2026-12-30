import Foundation
import SwiftUI
import WidgetKit

/// Owns the saved `BankState`, applies changes, saves them, and updates Screen Time.
///
/// The bank lives in shared storage, because the Screen Time extension also writes to it
/// (it records how long each app was used), so every change starts from the latest saved copy.
@MainActor
final class BankStore: ObservableObject {
    @Published private(set) var state: BankState
    let screenTime: ScreenTimeController

    init(screenTime: ScreenTimeController) {
        self.screenTime = screenTime
        state = SharedStorage.loadBank() ?? BankState(day: Calendar.current.startOfDay(for: .now))
        refresh()
    }

    /// Call often (app open, timer). Picks up usage, handles the midnight reset and re-applies blocks.
    func refresh() {
        update { state, _ in
            if self.screenTime.checkForRevokedAccess() { state.markProtectionBroken() }
            if self.screenTime.shouldClearFalseRevokedWarning() { state.protectionBrokenToday = false }
        }
    }

    func addReps(_ exercise: Exercise, count: Int) {
        update { state, _ in state.addReps(exercise, count: count) }
    }

    /// Today's steps and miles run, from Apple Health.
    func noteHealth(steps: Int, milesRun: Double, day: Date) {
        update { state, _ in state.noteHealth(steps: steps, milesRun: milesRun, day: day) }
    }

    /// Applies last week's leaderboard result once. Returns false if that week was already applied.
    @discardableResult
    func applyWeeklyStakes(week: Date, bonus: Int, debt: Int) -> Bool {
        var applied = false
        update { state, _ in applied = state.applyWeeklyStakes(week: week, bonus: bonus, debt: debt) }
        return applied
    }

    /// Deletes past workouts and today's reps. Today's minutes go back to 0.
    func clearWorkoutHistory() {
        update { state, _ in state.clearWorkoutHistory() }
        rescheduleReminders()
    }

    func setCap(_ cap: Int) {
        update { state, _ in state.setCap(cap) }
    }

    func setCapSchedule(_ caps: [Int]) {
        update { state, _ in state.setCapSchedule(caps) }
    }

    func setGoal(_ minutes: Int) {
        update { state, _ in state.setGoal(minutes) }
    }

    func setFocusWindows(_ windows: [FocusWindow]) {
        update { state, _ in state.setFocusWindows(windows) }
    }

    /// Re-plans the daily reminder (after its settings change, or after a workout).
    func rescheduleReminders() {
        Reminders.rescheduleDaily(activeToday: state.activeToday)
    }

    func setPreventAppDeletion(_ on: Bool) {
        update { state, _ in state.setPreventAppDeletion(on) }
    }

    /// Adding items blocks them right away. Removed items stay blocked until tomorrow.
    func setBlockedItems(_ ids: [String]) {
        update { state, _ in
            for id in ids { state.addApp(id) }
            for id in state.blockedAppIDs where !ids.contains(id) { state.removeApp(id) }
        }
    }

    @discardableResult
    func useEmergencyUnlock() -> Bool {
        var didUnlock = false
        update { state, now in didUnlock = state.useEmergencyUnlock(now: now) }
        if didUnlock, let end = state.emergencyEndsAt {
            screenTime.emergencyStarted(endingAt: end)
        }
        return didUnlock
    }

    #if targetEnvironment(simulator)
    /// Lets you test the bank in the simulator, which has no camera. Not in real-phone builds.
    func simulatorAddReps(_ exercise: Exercise, count: Int) {
        addReps(exercise, count: count)
    }
    #endif

    private func update(_ change: (inout BankState, Date) -> Void) {
        let now = Date.now
        let saved = SharedStorage.loadBank() ?? state
        var next = saved
        next.rollOver(to: now)
        change(&next, now)
        if next != saved {
            SharedStorage.saveBank(next)
            WidgetCenter.shared.reloadAllTimelines()
            if next.activeToday != saved.activeToday || next.day != saved.day {
                Reminders.rescheduleDaily(activeToday: next.activeToday, now: now)
            }
        }
        if next != state { state = next }
        screenTime.apply(next, now: now)
    }
}
