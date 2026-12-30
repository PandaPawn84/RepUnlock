import Combine
import FamilyControls
import Foundation

/// The app's connection to Screen Time: asks for permission, and applies the bank's
/// balances as real blocks whenever anything changes.
@MainActor
final class ScreenTimeController: ObservableObject {
    @Published private(set) var status: AuthorizationStatus
    @Published private(set) var lastError: String?

    private var cancellable: AnyCancellable?
    private let wasApprovedKey = "screenTimeWasApproved"
    /// When the app started. Right after launch iOS briefly reports "not decided yet"
    /// before the real status loads, so that alone must not count as access being turned off.
    private let launchedAt = Date.now

    init() {
        status = AuthorizationCenter.shared.authorizationStatus
        cancellable = AuthorizationCenter.shared.$authorizationStatus
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.status = $0 }
    }

    var isApproved: Bool { status == .approved }

    /// Shows Apple's Screen Time permission prompt.
    func requestAccess() async {
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            lastError = nil
        } catch {
            lastError = "Screen Time access wasn't granted: \(error.localizedDescription)"
        }
        status = AuthorizationCenter.shared.authorizationStatus
    }

    /// True if Screen Time access was on before and has since been switched off.
    /// That's how someone would get around the blocks, so it breaks the streak.
    func checkForRevokedAccess() -> Bool {
        let defaults = SharedStorage.defaults
        status = AuthorizationCenter.shared.authorizationStatus
        if isApproved {
            defaults.set(true, forKey: wasApprovedKey)
            return false
        }
        guard defaults.bool(forKey: wasApprovedKey) else { return false }
        switch status {
        case .denied:
            return true
        case .notDetermined:
            // Only believe "not decided" once it has stuck around well past launch.
            return Date.now.timeIntervalSince(launchedAt) > 15
        default:
            return false
        }
    }

    /// One-time repair for the false "Screen Time access was turned off" warning that the
    /// launch-timing bug above caused. Returns true once, the first time access is confirmed on.
    func shouldClearFalseRevokedWarning() -> Bool {
        let key = "repairedFalseRevokedWarning.v1"
        let defaults = SharedStorage.defaults
        guard isApproved, !defaults.bool(forKey: key) else { return false }
        defaults.set(true, forKey: key)
        return true
    }

    /// Call after every change to the bank.
    func apply(_ state: BankState, now: Date) {
        guard isApproved else { return }
        ScreenTimeEngine.applyShields(for: state, now: now)
        ScreenTimeEngine.startUsageMonitoring(for: state)
        ScreenTimeEngine.startFocusMonitoring(for: state)
    }

    func emergencyStarted(endingAt end: Date) {
        guard isApproved else { return }
        ScreenTimeEngine.startEmergencyTimer(endingAt: end)
    }
}
