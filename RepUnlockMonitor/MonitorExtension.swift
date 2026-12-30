import DeviceActivity
import Foundation
import ManagedSettings
import WidgetKit

/// Runs in the background, started by iOS (not by RepUnlock), so blocking keeps working
/// even when the app is closed:
/// - at midnight it starts the new day and locks everything,
/// - every minute a blocked app is used, it records that and locks the app once it's out of time,
/// - when an emergency unlock ends, it locks everything again,
/// - when focus hours start or end, it locks or unlocks apps.
final class MonitorExtension: DeviceActivityMonitor {
    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        refresh(activity)
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        refresh(activity)
    }

    override func eventDidReachThreshold(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {
        super.eventDidReachThreshold(event, activity: activity)
        guard let usage = ScreenTimeEngine.usage(from: event) else { return }
        let state = SharedStorage.updateBank { $0.noteTotalUsage(app: usage.id, minutes: usage.minutes) }
        ScreenTimeEngine.applyShields(for: state)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func refresh(_ activity: DeviceActivityName) {
        let state = SharedStorage.updateBank { _ in }
        // iOS can call this a few seconds before a focus window's boundary, so look slightly ahead.
        let now = activity.isFocus ? Date.now.addingTimeInterval(30) : .now
        ScreenTimeEngine.applyShields(for: state, now: now)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
