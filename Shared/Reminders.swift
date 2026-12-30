import Foundation
import UserNotifications

/// Workout reminders. Settings live in shared storage so the block screen can use them too.
enum Reminders {
    private static let dailyEnabledKey = "reminder.dailyEnabled"
    private static let dailyMinuteKey = "reminder.dailyMinute"
    private static let nudgeEnabledKey = "reminder.shieldNudge"
    private static let allowedKey = "reminder.notificationsAllowed"
    private static let dailyPrefix = "daily-reminder-"
    private static let daysAhead = 14

    static var dailyEnabled: Bool {
        get { SharedStorage.defaults.bool(forKey: dailyEnabledKey) }
        set { SharedStorage.defaults.set(newValue, forKey: dailyEnabledKey) }
    }

    /// Minutes after midnight. Default 6:00 PM.
    static var dailyMinute: Int {
        get { SharedStorage.defaults.object(forKey: dailyMinuteKey) as? Int ?? 18 * 60 }
        set { SharedStorage.defaults.set(newValue, forKey: dailyMinuteKey) }
    }

    /// Shows a "Start a workout" button on the block screen that sends a notification
    /// you can tap to jump into RepUnlock.
    static var shieldNudgeEnabled: Bool {
        get { SharedStorage.defaults.bool(forKey: nudgeEnabledKey) }
        set { SharedStorage.defaults.set(newValue, forKey: nudgeEnabledKey) }
    }

    /// Whether notifications were allowed, last time the app checked.
    static var notificationsAllowed: Bool {
        get { SharedStorage.defaults.bool(forKey: allowedKey) }
        set { SharedStorage.defaults.set(newValue, forKey: allowedKey) }
    }

    /// Asks for notification permission (only shows Apple's prompt the first time).
    static func requestPermission() async -> Bool {
        let granted = (try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        notificationsAllowed = granted
        return granted
    }

    static func refreshPermission() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        notificationsAllowed = settings.authorizationStatus == .authorized
            || settings.authorizationStatus == .provisional
    }

    /// Schedules the daily reminder for the next two weeks, skipping today if you've already
    /// worked out. Called whenever the app opens or reps are added, so it stays current.
    static func rescheduleDaily(activeToday: Bool, now: Date = .now, calendar: Calendar = .current) {
        let center = UNUserNotificationCenter.current()
        let ids = (0..<daysAhead + 1).map { "\(dailyPrefix)\($0)" }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        guard dailyEnabled, notificationsAllowed else { return }

        let today = calendar.startOfDay(for: now)
        for offset in 0...daysAhead {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let fire = calendar.date(byAdding: .minute, value: dailyMinute, to: day),
                  fire > now, !(offset == 0 && activeToday) else { continue }
            let content = UNMutableNotificationContent()
            content.title = "Your apps are waiting"
            content.body = "A quick set earns your screen time for today. Tap to start."
            content.sound = .default
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            center.add(UNNotificationRequest(identifier: "\(dailyPrefix)\(offset)", content: content, trigger: trigger))
        }
    }

    /// Sent from the block screen's "Start a workout" button. Tapping it opens RepUnlock.
    static func sendWorkoutNudge(appName: String?) {
        let content = UNMutableNotificationContent()
        content.title = "Earn time for \(appName ?? "your apps")"
        content.body = "Tap to open RepUnlock and start a set."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        UNUserNotificationCenter.current()
            .add(UNNotificationRequest(identifier: "workout-nudge", content: content, trigger: trigger))
    }
}
