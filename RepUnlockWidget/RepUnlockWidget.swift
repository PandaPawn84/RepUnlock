import SwiftUI
import WidgetKit

// The Home Screen and Lock Screen widget. It reads the same saved bank as the app,
// and the app and the background monitor ask it to refresh whenever something changes.

struct BankEntry: TimelineEntry {
    let date: Date
    let state: BankState
}

struct BankProvider: TimelineProvider {
    func placeholder(in context: Context) -> BankEntry {
        var state = BankState(day: Calendar.current.startOfDay(for: .now))
        state.addReps(.pushup, count: 24)
        return BankEntry(date: .now, state: state)
    }

    func getSnapshot(in context: Context, completion: @escaping (BankEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : current())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BankEntry>) -> Void) {
        let entry = current()
        // Refresh after midnight (new day) and otherwise every 30 minutes.
        let midnight = Calendar.current.startOfDay(for: .now.addingTimeInterval(86_400))
        let next = min(midnight.addingTimeInterval(60), Date.now.addingTimeInterval(30 * 60))
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    private func current() -> BankEntry {
        var state = SharedStorage.loadBank() ?? BankState(day: Calendar.current.startOfDay(for: .now))
        state.rollOver(to: .now)
        return BankEntry(date: .now, state: state)
    }
}

// MARK: - Colors (same values as Theme.swift in the app)

private enum W {
    static let background = Color(red: 0.067, green: 0.067, blue: 0.075)
    static let raised = Color(red: 0.149, green: 0.149, blue: 0.161)
    static let chalk = Color(red: 0.949, green: 0.945, blue: 0.929)
    static let accent = Color(red: 0.247, green: 0.831, blue: 0.494)
    static let warning = Color(red: 0.910, green: 0.663, blue: 0.290)
    static func font(_ size: CGFloat, bold: Bool = false) -> Font {
        .system(size: size, weight: bold ? .semibold : .medium, design: .rounded)
    }
}

/// What the widget shows as the main status line.
private func statusLine(_ state: BankState) -> String {
    if let focus = state.activeFocusWindow(at: .now) { return "\(focus.name) — locked" }
    if !state.goalMet { return "\(state.goalMinutesLeft) min to goal" }
    if state.capReached { return "Cap reached" }
    if state.creditedMinutes == 0 { return "Apps locked" }
    return "\(state.creditedMinutes) min per app"
}

// MARK: - Views

struct RepUnlockWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BankEntry

    private var state: BankState { entry.state }
    private var progress: Double { Double(state.creditedMinutes) / Double(max(state.dailyCap, 1)) }

    var body: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .accessoryInline: inline
        case .systemMedium: medium
        default: small
        }
    }

    private var ring: some View {
        ZStack {
            Circle().stroke(W.raised, lineWidth: 8)
            Circle()
                .trim(from: 0, to: min(progress, 1))
                .stroke(W.accent, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(progress > 0 ? 1 : 0)
                // On a tinted or clear Home Screen, the ring takes the accent tint so it stands out.
                .widgetAccentable()
            VStack(spacing: 0) {
                Text("\(state.creditedMinutes)").font(W.font(26, bold: true)).monospacedDigit()
                    .foregroundStyle(.white).minimumScaleFactor(0.6)
                Text("min").font(W.font(11)).foregroundStyle(.white.opacity(0.6))
            }
        }
    }

    private var streakPill: some View {
        HStack(spacing: 2) {
            Image(systemName: "flame.fill")
            Text("\(state.streak())").monospacedDigit()
        }
        .font(W.font(12, bold: true))
        .foregroundStyle(state.streak() > 0 ? W.warning : .white.opacity(0.6))
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Today").font(W.font(11, bold: true)).foregroundStyle(W.chalk.opacity(0.58))
                Spacer()
                streakPill
            }
            ring.frame(width: 78, height: 78).frame(maxWidth: .infinity)
            Text(statusLine(state)).font(W.font(12, bold: true)).foregroundStyle(W.chalk)
                .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
        }
        .widgetURL(URL(string: "repunlock://today"))
        .containerBackground(for: .widget) { W.background }
    }

    private var medium: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Today").font(W.font(11, bold: true)).foregroundStyle(W.chalk.opacity(0.58))
                    Spacer()
                    streakPill
                }
                ring.frame(width: 84, height: 84)
                Text(statusLine(state)).font(W.font(12, bold: true)).foregroundStyle(W.chalk)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(width: 120)
            // One way in: start moving, and the app recognizes the exercise.
            Link(destination: URL(string: "repunlock://workout")!) {
                VStack(spacing: 8) {
                    Image(systemName: "figure.run")
                        .font(.system(size: 26, weight: .semibold))
                    Text("Start moving").font(W.font(14, bold: true))
                }
                .foregroundStyle(W.background)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(W.accent, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .widgetURL(URL(string: "repunlock://today"))
        .containerBackground(for: .widget) { W.background }
    }

    private var circular: some View {
        Gauge(value: min(progress, 1)) {
            Image(systemName: "figure.strengthtraining.functional")
        } currentValueLabel: {
            Text("\(state.creditedMinutes)").monospacedDigit()
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .widgetURL(URL(string: "repunlock://today"))
        .containerBackground(for: .widget) { Color.clear }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: "figure.strengthtraining.functional")
                Text("RepUnlock").font(W.font(13, bold: true))
                Spacer()
                Image(systemName: "flame.fill")
                Text("\(state.streak())").monospacedDigit()
            }
            .font(W.font(12, bold: true))
            Text(statusLine(state)).font(W.font(14, bold: true))
            ProgressView(value: min(progress, 1)).tint(.white)
        }
        .widgetURL(URL(string: "repunlock://today"))
        .containerBackground(for: .widget) { Color.clear }
    }

    private var inline: some View {
        Label("\(statusLine(state)) · \(state.streak())🔥", systemImage: "figure.strengthtraining.functional")
            .widgetURL(URL(string: "repunlock://today"))
            .containerBackground(for: .widget) { Color.clear }
    }
}

// MARK: - Widget

struct RepUnlockStatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RepUnlockStatus", provider: BankProvider()) { entry in
            RepUnlockWidgetView(entry: entry)
        }
        .configurationDisplayName("RepUnlock")
        .description("Minutes earned today, your streak, and a quick way to start a workout.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

@main
struct RepUnlockWidgets: WidgetBundle {
    var body: some Widget {
        RepUnlockStatusWidget()
    }
}
