import Foundation

/// Storage shared by the app and its Screen Time extensions, through an App Group.
/// The extensions run as separate little programs, so this is how they see your balance.
enum SharedStorage {
    static let appGroup = "group.com.adenhochberg.RepUnlock"
    private static let bankKey = "bankState.v1"

    static var defaults: UserDefaults { UserDefaults(suiteName: appGroup) ?? .standard }

    /// Loads the bank. The first time, moves it over from where older versions saved it.
    static func loadBank() -> BankState? {
        if let state = decode(defaults.data(forKey: bankKey)) { return state }
        if let old = decode(UserDefaults.standard.data(forKey: bankKey)) {
            saveBank(old)
            return old
        }
        return nil
    }

    static func saveBank(_ state: BankState) {
        if let data = try? JSONEncoder().encode(state) {
            defaults.set(data, forKey: bankKey)
        }
    }

    /// Loads, changes, and saves in one go. Used by the extensions.
    static func updateBank(now: Date = .now, _ change: (inout BankState) -> Void) -> BankState {
        var state = loadBank() ?? BankState(day: Calendar.current.startOfDay(for: now))
        state.rollOver(to: now)
        change(&state)
        saveBank(state)
        return state
    }

    private static func decode(_ data: Data?) -> BankState? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(BankState.self, from: data)
    }
}
