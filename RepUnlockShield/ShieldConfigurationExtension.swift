import ManagedSettings
import ManagedSettingsUI
import UIKit

/// Draws the screen you see when you open a blocked app.
final class ShieldConfigurationExtension: ShieldConfigurationDataSource {
    override func configuration(shielding application: Application) -> ShieldConfiguration {
        make(name: application.localizedDisplayName, id: application.token.map { BlockedItem.app($0).id })
    }

    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration {
        make(name: application.localizedDisplayName, id: category.token.map { BlockedItem.category($0).id })
    }

    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration {
        make(name: webDomain.domain, id: webDomain.token.map { BlockedItem.web($0).id })
    }

    override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration {
        make(name: webDomain.domain, id: category.token.map { BlockedItem.category($0).id })
    }

    private func make(name: String?, id: String?) -> ShieldConfiguration {
        var state = SharedStorage.loadBank() ?? BankState(day: Calendar.current.startOfDay(for: .now))
        state.rollOver(to: .now)

        let appName = name ?? "This app"
        var title = "\(appName) is locked"
        var symbol = "lock.fill"
        let message: String
        switch state.lockReason(forApp: id, at: .now) {
        case .focus(let focusName, let until)?:
            title = "\(focusName) time"
            symbol = "moon.fill"
            let end = until.map { " until \($0.formatted(date: .omitted, time: .shortened))" } ?? ""
            message = "\(appName) stays locked\(end), even with minutes left."
        case .goal(let left)?:
            symbol = "target"
            message = "Hit today's goal first: earn \(left) more min to unlock your apps."
        case .capReached?:
            message = "You've used all \(state.dailyCap) minutes you can earn today. It resets at midnight."
        case .debt(let minutes)?:
            message = "You owe \(minutes) min from an emergency unlock. A quick set pays it back and earns time."
        case .usedUp(let minutes)?:
            message = "You've used the \(minutes) min you earned today. Do another set in RepUnlock to earn more."
        case .nothingEarned?, nil:
            message = "Earn time with a quick set in RepUnlock. One push-up = 1 minute."
        }

        // Same colors as the app's design system (Theme.swift).
        let chalk = UIColor(red: 0.949, green: 0.945, blue: 0.929, alpha: 1)
        let base = UIColor(red: 0.067, green: 0.067, blue: 0.075, alpha: 0.94)
        let icon = UIImage(systemName: symbol,
                           withConfiguration: UIImage.SymbolConfiguration(pointSize: 52, weight: .medium))?
            .withTintColor(chalk, renderingMode: .alwaysOriginal)
        let canNudge = Reminders.shieldNudgeEnabled && Reminders.notificationsAllowed
        return ShieldConfiguration(
            backgroundBlurStyle: .systemUltraThinMaterialDark,
            backgroundColor: base,
            icon: icon,
            title: ShieldConfiguration.Label(text: title, color: chalk),
            subtitle: ShieldConfiguration.Label(text: message, color: chalk.withAlphaComponent(0.7)),
            primaryButtonLabel: ShieldConfiguration.Label(text: "Got it", color: base.withAlphaComponent(1)),
            primaryButtonBackgroundColor: chalk,
            secondaryButtonLabel: canNudge ? ShieldConfiguration.Label(text: "Start a workout", color: chalk) : nil)
    }
}
