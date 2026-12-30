import DeviceActivity
import Foundation
import ManagedSettings

extension DeviceActivityName {
    /// Runs every day from midnight to midnight and reports how long each blocked app is used.
    static let daily = Self("repunlock.daily")
    /// A one-off timer that re-locks everything when an emergency unlock ends.
    static let emergency = Self("repunlock.emergency")

    /// One schedule per focus window, so shields go up and come down on time.
    static func focus(_ index: Int) -> Self { Self("repunlock.focus.\(index)") }

    var isFocus: Bool { rawValue.hasPrefix("repunlock.focus.") }
}

extension ManagedSettingsStore.Name {
    static let repUnlock = Self("repunlock")
}

/// Turns the bank's balances into real Screen Time blocking. Used by the app and the extensions.
enum ScreenTimeEngine {
    private static let monitoredItemsKey = "monitoredItems"
    private static let monitorSignatureKey = "monitorSignature"
    private static let focusSignatureKey = "focusSignature"
    private static let focusCountKey = "focusScheduleCount"

    // MARK: - Shields

    /// Locks every blocked app that's out of minutes, and unlocks the rest.
    static func applyShields(for state: BankState, now: Date = .now) {
        let store = ManagedSettingsStore(named: .repUnlock)
        var apps = Set<ApplicationToken>()
        var categories = Set<ActivityCategoryToken>()
        var webDomains = Set<WebDomainToken>()
        for item in state.itemsToShield(at: now).blockedItems {
            switch item {
            case .app(let token): apps.insert(token)
            case .category(let token): categories.insert(token)
            case .web(let token): webDomains.insert(token)
            }
        }
        store.shield.applications = apps.isEmpty ? nil : apps
        store.shield.applicationCategories = categories.isEmpty ? nil : .specific(categories)
        store.shield.webDomainCategories = categories.isEmpty ? nil : .specific(categories)
        store.shield.webDomains = webDomains.isEmpty ? nil : webDomains
        store.application.denyAppRemoval = state.preventAppDeletion ? true : nil
    }

    /// Removes every restriction RepUnlock has set.
    static func clearAll() {
        ManagedSettingsStore(named: .repUnlock).clearAllSettings()
        let center = DeviceActivityCenter()
        center.stopMonitoring(center.activities)
        SharedStorage.defaults.removeObject(forKey: monitorSignatureKey)
        SharedStorage.defaults.removeObject(forKey: focusSignatureKey)
    }

    // MARK: - Usage tracking

    /// Asks Screen Time to report each blocked app's usage minute by minute (every 5 minutes
    /// past the first hour). Only restarts when the app list or cap changed.
    static func startUsageMonitoring(for state: BankState) {
        let ids = state.blockedAppIDs
        let cap = state.largestCap
        let signature = "\(cap)|" + ids.joined(separator: ",")
        let defaults = SharedStorage.defaults
        guard defaults.string(forKey: monitorSignatureKey) != signature else { return }

        let center = DeviceActivityCenter()
        center.stopMonitoring([.daily])
        defaults.set(ids, forKey: monitoredItemsKey)
        guard !ids.isEmpty else {
            defaults.set(signature, forKey: monitorSignatureKey)
            return
        }

        let thresholds = Array(1...min(cap, 60)) + (cap > 60 ? Array(stride(from: 65, through: cap, by: 5)) : [])
        var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]
        for (index, id) in ids.enumerated() {
            guard let item = BlockedItem(id: id) else { continue }
            for minutes in thresholds {
                events[DeviceActivityEvent.Name("use|\(index)|\(minutes)")] = event(for: item, minutes: minutes)
            }
        }
        let schedule = DeviceActivitySchedule(intervalStart: DateComponents(hour: 0, minute: 0, second: 0),
                                              intervalEnd: DateComponents(hour: 23, minute: 59, second: 59),
                                              repeats: true)
        do {
            try center.startMonitoring(.daily, during: schedule, events: events)
            defaults.set(signature, forKey: monitorSignatureKey)
        } catch {
            defaults.removeObject(forKey: monitorSignatureKey)
        }
    }

    private static func event(for item: BlockedItem, minutes: Int) -> DeviceActivityEvent {
        let threshold = DateComponents(minute: minutes)
        let apps: Set<ApplicationToken>, categories: Set<ActivityCategoryToken>, webDomains: Set<WebDomainToken>
        switch item {
        case .app(let token): (apps, categories, webDomains) = ([token], [], [])
        case .category(let token): (apps, categories, webDomains) = ([], [token], [])
        case .web(let token): (apps, categories, webDomains) = ([], [], [token])
        }
        if #available(iOS 17.4, *) {
            // Count everything used today, even before monitoring (re)started.
            return DeviceActivityEvent(applications: apps, categories: categories, webDomains: webDomains,
                                       threshold: threshold, includesPastActivity: true)
        }
        return DeviceActivityEvent(applications: apps, categories: categories, webDomains: webDomains,
                                   threshold: threshold)
    }

    /// Which blocked item an event is about, and how many minutes it has now been used today.
    static func usage(from event: DeviceActivityEvent.Name) -> (id: String, minutes: Int)? {
        let parts = event.rawValue.split(separator: "|")
        guard parts.count == 3, parts[0] == "use", let index = Int(parts[1]), let minutes = Int(parts[2]) else { return nil }
        let ids = SharedStorage.defaults.stringArray(forKey: monitoredItemsKey) ?? []
        guard ids.indices.contains(index) else { return nil }
        return (ids[index], minutes)
    }

    // MARK: - Focus hours

    /// Starts a daily schedule for each focus window. The monitor extension re-checks the shields
    /// when each one starts and ends (the bank decides which weekdays actually count).
    static func startFocusMonitoring(for state: BankState) {
        let windows = state.focusWindows
        let signature = windows.map { "\($0.startMinute)-\($0.endMinute)" }.joined(separator: ",")
        let defaults = SharedStorage.defaults
        guard defaults.string(forKey: focusSignatureKey) != signature else { return }

        let center = DeviceActivityCenter()
        let previous = max(defaults.integer(forKey: focusCountKey), BankRules.maxFocusWindows * 2)
        center.stopMonitoring((0..<previous).map { DeviceActivityName.focus($0) })
        var started = 0
        for (index, window) in windows.enumerated() {
            let schedule = DeviceActivitySchedule(
                intervalStart: DateComponents(hour: window.startMinute / 60, minute: window.startMinute % 60),
                intervalEnd: DateComponents(hour: window.endMinute / 60, minute: window.endMinute % 60),
                repeats: true)
            if (try? center.startMonitoring(.focus(index), during: schedule)) != nil { started += 1 }
        }
        defaults.set(windows.count, forKey: focusCountKey)
        if started == windows.count { defaults.set(signature, forKey: focusSignatureKey) }
        else { defaults.removeObject(forKey: focusSignatureKey) }
    }

    // MARK: - Emergency unlock

    /// Screen Time schedules must be at least 15 minutes long, so this one starts in the past
    /// and ends when the unlock does. The monitor extension re-locks everything at the end.
    static func startEmergencyTimer(endingAt end: Date) {
        let calendar = Calendar.current
        let parts: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .second]
        let schedule = DeviceActivitySchedule(
            intervalStart: calendar.dateComponents(parts, from: end.addingTimeInterval(-16 * 60)),
            intervalEnd: calendar.dateComponents(parts, from: end),
            repeats: false)
        let center = DeviceActivityCenter()
        center.stopMonitoring([.emergency])
        try? center.startMonitoring(.emergency, during: schedule)
    }
}
