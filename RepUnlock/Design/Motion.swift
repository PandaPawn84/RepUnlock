import SwiftUI
import UIKit

/// RepUnlock's motion system. Every screen uses these so animations feel like one app:
/// springy entrances, numbers that count up, confetti for real wins, and a light shimmer
/// on things you've earned. All of it steps aside when Reduce Motion is on.
enum Motion {
    /// Ordinary arrivals settle without overshoot (critically damped). Bounce is saved for
    /// celebrations, so it still means something when it shows up.
    static let entrance = Animation.smooth(duration: 0.5)
    static let stagger = 0.06
    static let settle = Animation.smooth(duration: 0.4)
    /// Celebrations only: goal hit, every-10-reps, new badge.
    static let pop = Animation.spring(duration: 0.45, bounce: 0.3)
}

// MARK: - Entrances

/// Fades and slides a view up the first time it appears, `index` steps after the first one.
private struct EntranceModifier: ViewModifier {
    let index: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 16)
            .onAppear {
                guard !shown else { return }
                if reduceMotion { shown = true; return }
                withAnimation(Motion.entrance.delay(Double(index) * Motion.stagger)) { shown = true }
            }
    }
}

/// Scales a view up from small with a bounce the first time it appears.
private struct PopInModifier: ViewModifier {
    let delay: Double
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(shown || reduceMotion ? 1 : 0.9)
            .opacity(shown ? 1 : 0)
            .onAppear {
                guard !shown else { return }
                if reduceMotion { shown = true; return }
                withAnimation(Motion.settle.delay(delay)) { shown = true }
            }
    }
}

extension View {
    /// Slide-up entrance. Give each section the next index so they arrive one after another.
    func entrance(_ index: Int = 0) -> some View { modifier(EntranceModifier(index: index)) }

    /// Fades and grows in slightly the first time it appears.
    func popIn(delay: Double = 0) -> some View { modifier(PopInModifier(delay: delay)) }

    /// A single band of light that sweeps across the view once when it appears.
    func shimmer(_ active: Bool = true) -> some View { modifier(ShimmerModifier(active: active)) }
}

// MARK: - Counting numbers

/// A number SwiftUI can animate between values, so it visibly counts.
private struct AnimatedNumber: View, Animatable {
    var value: Double
    var prefix: String
    var suffix: String

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text("\(prefix)\(Int(value.rounded()).formatted())\(suffix)").monospacedDigit()
    }
}

/// Counts up from `from` to `value` when it first appears, then rolls to new values as they change.
struct CountUpText: View {
    let value: Int
    var from = 0
    var prefix = ""
    var suffix = ""
    var delay = 0.0
    var duration = 0.9

    @State private var shown: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        AnimatedNumber(value: shown ?? Double(from), prefix: prefix, suffix: suffix)
            .onAppear {
                guard shown == nil else { return }
                if reduceMotion || value == from { shown = Double(value); return }
                shown = Double(from)
                withAnimation(.easeOut(duration: duration).delay(delay)) { shown = Double(value) }
            }
            .onChange(of: value) { _, new in
                withAnimation(.snappy(duration: 0.5)) { shown = Double(new) }
            }
    }
}

// MARK: - Shimmer and glow

private struct ShimmerModifier: ViewModifier {
    let active: Bool
    @State private var swept = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if active && !reduceMotion {
            content
                .overlay {
                    GeometryReader { geo in
                        let band = max(geo.size.width * 0.5, 40)
                        LinearGradient(colors: [.clear, .white.opacity(0.3), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: band)
                            .offset(x: swept ? geo.size.width + band : -band)
                    }
                    .mask(content)
                    .allowsHitTesting(false)
                }
                .onAppear {
                    guard !swept else { return }
                    withAnimation(.easeInOut(duration: 1.0).delay(0.7)) { swept = true }
                }
        } else {
            content
        }
    }
}

// MARK: - Confetti

/// A burst of confetti. It fires whenever `trigger` changes (and on appear if `fireOnAppear`).
/// `power` scales how far it flies: 1 fills the screen, 0.3 makes a small pop of sparks.
struct ConfettiBurst: View {
    var trigger: Int = 0
    var fireOnAppear = false
    var count = 90
    var power = 1.0
    var origin = UnitPoint(x: 0.5, y: 0.35)
    var colors: [Color] = [Theme.accent, Theme.warning, .white, Theme.accent.opacity(0.7), Color(red: 0.55, green: 1, blue: 0.75)]

    private struct Piece {
        let angle: Double
        let speed: Double
        let spin: Double
        let size: Double
        let wobble: Double
        let color: Color
        let round: Bool
    }

    @State private var pieces: [Piece] = []
    @State private var startedAt: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var duration: Double { 1.2 + 1.4 * min(power, 1) }

    var body: some View {
        TimelineView(.animation(paused: startedAt == nil)) { timeline in
            Canvas { context, size in
                guard let startedAt else { return }
                let t = timeline.date.timeIntervalSince(startedAt)
                guard t < duration else { return }
                let start = CGPoint(x: size.width * origin.x, y: size.height * origin.y)
                let gravity = 1300 * power
                for piece in pieces {
                    let x = start.x + cos(piece.angle) * piece.speed * t + sin(t * 4 + piece.wobble) * 10 * power
                    let y = start.y + sin(piece.angle) * piece.speed * t + 0.5 * gravity * t * t
                    var c = context
                    c.opacity = max(0, 1 - pow(t / duration, 2))
                    c.translateBy(x: x, y: y)
                    c.rotate(by: .radians(piece.spin * t))
                    let rect = CGRect(x: -piece.size / 2, y: -piece.size * 0.3, width: piece.size, height: piece.size * 0.6)
                    let path = piece.round ? Path(ellipseIn: CGRect(x: -piece.size / 3, y: -piece.size / 3,
                                                                     width: piece.size * 0.66, height: piece.size * 0.66))
                                           : Path(roundedRect: rect, cornerRadius: 1.5)
                    c.fill(path, with: .color(piece.color))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { if fireOnAppear { fire() } }
        .onChange(of: trigger) { _, _ in fire() }
    }

    private func fire() {
        guard !reduceMotion else { return }
        pieces = (0..<count).map { _ in
            Piece(angle: -.pi / 2 + .random(in: -1.15...1.15),
                  speed: .random(in: 420...980) * power,
                  spin: .random(in: -9...9),
                  size: .random(in: 7...12) * (power < 0.6 ? 0.8 : 1),
                  wobble: .random(in: 0...(2 * .pi)),
                  color: colors.randomElement() ?? Theme.accent,
                  round: Bool.random())
        }
        let now = Date.now
        startedAt = now
        Task {
            try? await Task.sleep(for: .seconds(duration + 0.1))
            if startedAt == now { startedAt = nil }
        }
    }
}

// MARK: - Haptics

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func thump() { UIImpactFeedbackGenerator(style: .heavy).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
}
