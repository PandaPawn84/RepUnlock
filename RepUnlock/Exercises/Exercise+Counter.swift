import Foundation

extension Exercise {
    func makeCounter() -> RepCounter {
        switch self {
        case .pushup: PushupCounter()
        case .pullup: PullupCounter()
        case .squat: SquatCounter()
        case .jumpingJack: JumpingJackCounter()
        case .lunge: SquatCounter(thresholds: .lunge, wording: .lunge)
        case .situp: SitupCounter()
        case .burpee: BurpeeCounter()
        case .plank: PlankCounter()
        }
    }
}
