import Foundation

/// The exercises you can earn time with. To add one: add a case, fill in each property,
/// write a `RepCounter` for it (in RepUnlock/Exercises), and add setup steps to the guide.
enum Exercise: String, Codable, CaseIterable, Identifiable {
    case pushup
    case pullup
    case squat
    case jumpingJack
    case lunge
    case situp
    case burpee
    case plank

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .pushup: "Push-ups"
        case .pullup: "Pull-ups"
        case .squat: "Squats"
        case .jumpingJack: "Jumping jacks"
        case .lunge: "Lunges"
        case .situp: "Sit-ups"
        case .burpee: "Burpees"
        case .plank: "Plank"
        }
    }

    /// Timed exercises count seconds held instead of reps.
    var isTimed: Bool { self == .plank }

    /// Minutes earned for every blocked app, per rep (per second for timed exercises).
    var minutesPerRep: Double {
        switch self {
        case .pushup: 1
        case .pullup: 1
        case .squat: 0.5
        case .jumpingJack: 0.25
        case .lunge: 0.5
        case .situp: 0.5
        case .burpee: 1
        case .plank: 1.0 / 30
        }
    }

    /// "1 min per rep", "1 min per 2 reps", "1 min per 30 s".
    var rateText: String {
        if isTimed { return "1 min per \(Int((1 / minutesPerRep).rounded())) s" }
        if minutesPerRep >= 1 {
            let minutes = minutesPerRep.rounded() == minutesPerRep ? "\(Int(minutesPerRep))" : "\(minutesPerRep)"
            return "\(minutes) min per rep"
        }
        return "1 min per \(Int((1 / minutesPerRep).rounded())) reps"
    }

    /// How an amount of this exercise reads: "12 reps" or "1:05".
    func amountText(_ amount: Int) -> String {
        if isTimed { return String(format: "%d:%02d", amount / 60, amount % 60) }
        return amount == 1 ? "1 rep" : "\(amount) reps"
    }

    var symbolName: String {
        switch self {
        case .pushup: "figure.strengthtraining.functional"
        case .pullup: "figure.climbing"
        case .squat: "figure.cross.training"
        case .jumpingJack: "figure.mixed.cardio"
        case .lunge: "figure.step.training"
        case .situp: "figure.core.training"
        case .burpee: "figure.highintensity.intervaltraining"
        case .plank: "figure.pilates"
        }
    }
}
