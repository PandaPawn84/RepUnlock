import SwiftUI
import UIKit

/// RepUnlock's design system. Every screen uses these instead of one-off values.
///
/// Direction: a training log and a stopwatch. Honest, physical, a bit stubborn.
/// - Color: plain graphite surfaces, chalk-white text and primary buttons. Green means one
///   thing only, time you've earned or an app that's open. Amber marks achievements (streaks, badges) and warnings; red only errors.
/// - Type: SF Rounded, medium for text, semibold for titles. Numbers use monospaced digits.
/// - Depth: surface steps and hairlines, no glows or colored shadows.
/// - Spacing: 4-point grid.
enum Theme {
    // MARK: Color

    /// 60%: the base everything sits on.
    static let background = Color(red: 0.067, green: 0.067, blue: 0.075)     // #111113
    /// Cards.
    static let surface = Color(red: 0.102, green: 0.102, blue: 0.110)        // #1A1A1C
    /// Things on top of cards (tiles, rows, tracks, unearned dial ticks).
    static let raised = Color(red: 0.149, green: 0.149, blue: 0.161)         // #262629
    /// Chalk: primary buttons and the brightest text.
    static let chalk = Color(red: 0.949, green: 0.945, blue: 0.929)          // #F2F1ED
    /// Earned time and open apps. Nothing else is green.
    static let accent = Color(red: 0.247, green: 0.831, blue: 0.494)         // #3FD47E
    static let warning = Color(red: 0.910, green: 0.663, blue: 0.290)        // #E8A94A
    static let danger = Color(red: 0.898, green: 0.373, blue: 0.341)         // #E55F57

    /// Three text roles. Secondary on surface is about 6:1.
    static let textPrimary = chalk
    static let textBody = chalk.opacity(0.8)
    static let textSecondary = chalk.opacity(0.58)

    /// Hairline borders.
    static let hairline = chalk.opacity(0.08)
    /// Neutral, only for things that float over other content.
    static let shadow = Color.black.opacity(0.4)

    // MARK: Type (4 sizes, 2 weights)

    enum Size {
        static let hero: CGFloat = 56
        static let title: CGFloat = 22
        static let body: CGFloat = 17
        static let caption: CGFloat = 13
    }

    // Every style is tied to an iOS text style, so it grows and shrinks with the
    // person's Text Size setting (Dynamic Type). Sizes match the scale above at the default size.
    static let titleFont = Font.system(.title2, design: .rounded, weight: .semibold)  // 22 pt
    static let bodyFont = Font.system(.body, design: .rounded, weight: .medium)      // 17 pt
    // Medium, not regular: at regular weight SF Rounded is nearly indistinguishable from
    // the default system font, so small text read as "plain iOS". Medium shows the rounded terminals.
    static let bodyBold = Font.system(.body, design: .rounded, weight: .semibold)
    static let captionFont = Font.system(.footnote, design: .rounded, weight: .medium)  // 13 pt
    static let captionBold = Font.system(.footnote, design: .rounded, weight: .semibold)

    /// The big number. Scales with Text Size too, capped so it still fits inside the ring.
    static var heroFont: Font {
        let size = min(UIFontMetrics(forTextStyle: .largeTitle).scaledValue(for: Size.hero), 80)
        return .system(size: size, weight: .semibold, design: .rounded).monospacedDigit()
    }

    /// Letter spacing by size: tighter only on large type. Small text stays at 0.
    enum Tracking {
        static let hero: CGFloat = -1.2
        static let title: CGFloat = -0.3
    }

    // MARK: Spacing (8-point grid)

    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
        static let xxxl: CGFloat = 48
    }

    /// SF Rounded at a UIKit size, for the parts of iOS that SwiftUI fonts don't reach.
    static func uiFont(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        guard let rounded = base.fontDescriptor.withDesign(.rounded) else { return base }
        return UIFont(descriptor: rounded, size: size)
    }

    /// Navigation titles, tab bar labels and segmented controls are drawn by UIKit, so they need
    /// SF Rounded set separately or they fall back to the default iOS font.
    static func applyRoundedUIKitFonts() {
        let nav = UINavigationBar.appearance()
        nav.largeTitleTextAttributes = [.font: uiFont(34, .semibold), .foregroundColor: UIColor(Theme.chalk)]
        nav.titleTextAttributes = [.font: uiFont(17, .semibold), .foregroundColor: UIColor(Theme.chalk)]
        UIBarButtonItem.appearance().setTitleTextAttributes([.font: uiFont(17, .semibold)], for: .normal)
        let tab = UITabBarItem.appearance()
        tab.setTitleTextAttributes([.font: uiFont(10, .medium)], for: .normal)
        tab.setTitleTextAttributes([.font: uiFont(10, .semibold)], for: .selected)
        let segment = UISegmentedControl.appearance()
        segment.setTitleTextAttributes([.font: uiFont(13, .medium)], for: .normal)
    }

    enum Radius {
        static let card: CGFloat = 20
        static let control: CGFloat = 14
        static let small: CGFloat = 10
    }
}

// MARK: - Components

extension View {
    /// The small sentence-case label above a title or group ("Daily goal", "Reps").
    func eyebrow(_ color: Color = Theme.textSecondary) -> some View {
        font(Theme.captionBold).foregroundStyle(color)
    }

    /// Liquid Glass on iOS 26 and later, frosted material before that. Only for controls that
    /// float over content (like the workout buttons over the camera), never for content itself.
    @ViewBuilder
    func floatingGlass<S: Shape>(in shape: S, interactive: Bool = false) -> some View {
        if #available(iOS 26, *) {
            glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(.white.opacity(0.08), lineWidth: 1))
        }
    }

    /// Softly blurs content as it scrolls up under the status bar, instead of a hard edge.
    func statusBarFade() -> some View { modifier(StatusBarFade()) }
}

private struct StatusBarFade: ViewModifier {
    func body(content: Content) -> some View {
        GeometryReader { geo in
            content.overlay(alignment: .top) {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0),
                                                 .init(color: .black, location: 0.55),
                                                 .init(color: .clear, location: 1)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(height: geo.safeAreaInsets.top + 20)
                    .offset(y: -geo.safeAreaInsets.top)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// A rounded surface for a group of related things.
struct Card<Content: View>: View {
    var padding: CGFloat = Theme.Space.xl
    var highlight: Color? = nil
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .strokeBorder(highlight.map { $0.opacity(0.35) } ?? Theme.hairline, lineWidth: 1)
            )
    }
}

/// Chalk-white with dark text, in the thumb zone. One per screen.
struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color = Theme.chalk
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.bodyBold)
            .foregroundStyle(Theme.background)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(tint, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.smooth(duration: 0.2), value: configuration.isPressed)
    }
}

/// Quieter companion to the primary button: a raised surface with chalk text.
struct SecondaryButtonStyle: ButtonStyle {
    var tint: Color = Theme.textPrimary

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.bodyBold)
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.smooth(duration: 0.2), value: configuration.isPressed)
    }
}

/// Makes any tile or row shrink slightly when pressed.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.smooth(duration: 0.2), value: configuration.isPressed)
    }
}

/// An SF Symbol in the secondary text color. Icons never get their own colors, except
/// amber or red when they carry a warning. Large ones (empty states) sit on a neutral tile.
struct IconBadge: View {
    let symbol: String
    var tint: Color = Theme.accent
    var size: CGFloat = 40

    private var color: Color {
        tint == Theme.warning || tint == Theme.danger ? tint : Theme.textSecondary
    }

    var body: some View {
        if size >= 56 {
            Image(systemName: symbol)
                .font(.system(size: size * 0.4, weight: .medium))
                .foregroundStyle(color)
                .frame(width: size, height: size)
                .background(Theme.raised, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
        } else {
            Image(systemName: symbol)
                .font(.system(size: min(size * 0.5, 20), weight: .medium))
                .foregroundStyle(color)
                .frame(width: min(size, 28), height: min(size, 28))
        }
    }
}

/// A small rounded label, like "3-day streak".
struct Pill: View {
    let text: String
    var symbol: String? = nil
    var tint: Color = Theme.accent

    var body: some View {
        HStack(spacing: Theme.Space.xs) {
            if let symbol { Image(systemName: symbol) }
            Text(text).monospacedDigit()
        }
        .font(Theme.captionBold)
        .foregroundStyle(tint == Theme.accent ? Theme.textPrimary : tint)
        .padding(.horizontal, Theme.Space.m)
        .padding(.vertical, Theme.Space.s - 2)
        .background(Theme.raised, in: Capsule())
    }
}

/// Section heading with an optional trailing action.
struct SectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(Theme.titleFont).tracking(Theme.Tracking.title).foregroundStyle(Theme.textPrimary)
            Spacer()
            trailing
        }
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(_ title: String) {
        self.title = title
        self.trailing = EmptyView()
    }
}

/// A colored notice: warnings, debts, the emergency timer.
struct Banner<Content: View>: View {
    let symbol: String
    let tint: Color
    @ViewBuilder var content: Content

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            Image(systemName: symbol)
                .font(.system(size: Theme.Size.body, weight: .medium))
                .foregroundStyle(tint == Theme.accent ? Theme.textSecondary : tint)
                .frame(width: 24)
            content
                .font(Theme.bodyFont)
                .foregroundStyle(Theme.textBody)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Theme.Space.l)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                .strokeBorder(tint == Theme.accent ? Theme.hairline : tint.opacity(0.3), lineWidth: 1)
        )
    }
}

/// The one rich thing on Today: a stopwatch dial with a tick for every minute you can earn.
/// Earned minutes light up green, the rest stay graphite. Every fifth tick is longer, like a watch face.
struct MinuteDial: View, Animatable {
    /// 0...1 of the cap that's been earned.
    var progress: Double
    /// Minutes in the cap. Ticks are capped at 60 so they stay legible; each then stands for more than a minute.
    var cap: Int

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    private var ticks: Int { max(12, min(cap, 60)) }

    var body: some View {
        Canvas { context, size in
            let radius = min(size.width, size.height) / 2
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let lit = Int((Double(ticks) * min(max(progress, 0), 1)).rounded(.down))
            for i in 0..<ticks {
                let major = i % 5 == 0
                let length: CGFloat = major ? radius * 0.14 : radius * 0.08
                let angle = Double(i) / Double(ticks) * 2 * .pi - .pi / 2
                let outer = CGPoint(x: center.x + cos(angle) * (radius - 2), y: center.y + sin(angle) * (radius - 2))
                let inner = CGPoint(x: center.x + cos(angle) * (radius - 2 - length),
                                    y: center.y + sin(angle) * (radius - 2 - length))
                var path = Path()
                path.move(to: inner)
                path.addLine(to: outer)
                let color = i < lit ? Theme.accent : (major ? Theme.chalk.opacity(0.22) : Theme.raised)
                context.stroke(path, with: .color(color),
                               style: StrokeStyle(lineWidth: major ? 3 : 2, lineCap: .round))
            }
        }
    }
}

/// A thin bar, for per-app minutes left.
struct MiniBar: View {
    let progress: Double
    var tint: Color = Theme.accent

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.raised)
                Capsule().fill(tint).frame(width: geo.size.width * max(0, min(progress, 1)))
            }
        }
        .frame(height: 6)
        .animation(.spring(duration: 0.6), value: progress)
    }
}

extension View {
    /// The app-wide background: graphite with a faint green backlight at the top.
    func appBackground() -> some View {
        background {
            ZStack(alignment: .top) {
                Theme.background
                RadialGradient(colors: [Theme.accent.opacity(0.14), .clear], center: .top, startRadius: 0, endRadius: 420)
                    .frame(height: 520)
            }
            .ignoresSafeArea()
        }
    }
}
