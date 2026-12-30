import Foundation

/// What to show the user under the rep count.
struct RepFeedback: Equatable {
    enum Tone { case info, good, warning }

    var message: String
    var tone: Tone

    init(_ message: String, _ tone: Tone = .info) {
        self.message = message
        self.tone = tone
    }
}

/// Watches body poses frame by frame and counts only full, clean reps.
/// Each exercise has its own counter with its own rules.
protocol RepCounter: AnyObject {
    var reps: Int { get }
    /// `frame` is nil when no person was found. `time` is in seconds.
    func process(_ frame: PoseFrame?, at time: TimeInterval) -> RepFeedback
    /// Short technical readout of what the counter sees, for tuning.
    var debugInfo: String { get }
    /// True if the body is horizontal during this exercise, so detection should also try a turned picture.
    var bodyIsHorizontal: Bool { get }
}

/// Keeps an important message (a warning, or a count) on screen for a moment
/// so it doesn't flicker away on the next frame.
struct FeedbackLatch {
    private var held: RepFeedback?
    private var heldUntil: TimeInterval = 0

    mutating func hold(_ feedback: RepFeedback, at time: TimeInterval, for seconds: TimeInterval = 1.5) -> RepFeedback {
        held = feedback
        heldUntil = time + seconds
        return feedback
    }

    /// Returns the held message instead of routine info while it's still fresh.
    func pass(_ feedback: RepFeedback, at time: TimeInterval) -> RepFeedback {
        if let held, time < heldUntil, feedback.tone == .info { return held }
        return feedback
    }
}
