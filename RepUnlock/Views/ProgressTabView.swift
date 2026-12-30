import Charts
import SwiftUI

/// History, personal bests and badges.
struct ProgressTabView: View {
    @EnvironmentObject private var store: BankStore
    @State private var selectedBadge: Badge?
    @State private var chartReady = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private var stats: ProgressStats { ProgressStats(state: store.state) }

    var body: some View {
        let stats = stats
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xxl) {
                    VStack(alignment: .leading, spacing: Theme.Space.xs) {
                        Text("Progress").eyebrow()
                        Text(headline(stats)).font(Theme.titleFont).tracking(Theme.Tracking.title)
                            .foregroundStyle(Theme.textPrimary)
                    }
                    .entrance(0)
                    summaryGrid(stats).entrance(1)
                    weekCard(stats).entrance(2)
                    badgesSection(stats).entrance(3)
                    bestsSection(stats).entrance(4)
                }
                .padding(.horizontal, Theme.Space.l)
                .padding(.top, Theme.Space.s)
                .padding(.bottom, Theme.Space.xxxl)
            }
            .scrollIndicators(.hidden)
            .statusBarFade()
            .appBackground()
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                guard !chartReady else { return }
                withAnimation(.spring(duration: 0.9, bounce: 0.3).delay(0.35)) { chartReady = true }
            }
            .sheet(item: $selectedBadge) { badge in
                BadgeDetail(badge: badge)
                    .presentationDetents([.height(360)])
                    .presentationDragIndicator(.visible)
            }
        }
    }

    private func headline(_ stats: ProgressStats) -> String {
        let earned = stats.badges.filter(\.earned).count
        if stats.activeDays == 0 { return "No workouts logged yet" }
        if stats.currentStreak >= 3 { return "\(stats.currentStreak) days in a row" }
        return "\(stats.activeDays) \(stats.activeDays == 1 ? "day" : "days") logged · \(earned) \(earned == 1 ? "badge" : "badges")"
    }

    // MARK: - Summary

    private func summaryGrid(_ stats: ProgressStats) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Space.m),
                                 count: typeSize.isAccessibilitySize ? 1 : 2),
                  spacing: Theme.Space.m) {
            statTile(value: stats.currentStreak, label: "day streak", symbol: "flame.fill", tint: Theme.warning, index: 0)
            statTile(value: stats.bestStreak, label: "best streak", symbol: "crown.fill", tint: Theme.warning, index: 1)
            statTile(value: stats.totalReps, label: "total reps", symbol: "figure.strengthtraining.functional", tint: Theme.accent, index: 2)
            statTile(value: Int(stats.totalMinutesEarned), label: "minutes earned", symbol: "hourglass", tint: Theme.accent, index: 3)
        }
    }

    private func statTile(value: Int, label: String, symbol: String, tint: Color, index: Int) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            // A stat card is a number: label and figure, no decoration.
            VStack(alignment: .leading, spacing: 0) {
                CountUpText(value: value, delay: 0.2 + Double(index) * 0.08)
                    .font(Theme.titleFont).foregroundStyle(Theme.textPrimary)
                Text(label).font(Theme.captionFont).foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(Theme.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
            .strokeBorder(Theme.hairline, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value) \(label)")
    }

    // MARK: - This week

    private func weekCard(_ stats: ProgressStats) -> some View {
        let days = stats.recentDays(7)
        let total = days.reduce(0) { $0 + $1.minutesOrEstimate }
        return VStack(alignment: .leading, spacing: Theme.Space.l) {
            SectionHeader("This week")
            Card(padding: Theme.Space.l) {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                        CountUpText(value: Int(total), delay: 0.35).font(Theme.heroFont).tracking(Theme.Tracking.hero)
                            .foregroundStyle(Theme.textPrimary)
                        Text("min earned in 7 days").font(Theme.captionFont).foregroundStyle(Theme.textSecondary)
                    }
                    Chart(days, id: \.day) { day in
                        BarMark(x: .value("Day", day.day, unit: .day),
                                y: .value("Minutes", chartReady ? day.minutesOrEstimate : 0))
                            .foregroundStyle(Calendar.current.isDateInToday(day.day) ? Theme.accent : Theme.chalk.opacity(0.22))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .day)) { _ in
                            AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                            AxisGridLine().foregroundStyle(Theme.raised)
                            AxisValueLabel().foregroundStyle(Theme.textSecondary)
                        }
                    }
                    .chartYScale(domain: 0...max(days.map(\.minutesOrEstimate).max() ?? 0, 10))
                    .frame(height: 160)
                }
            }
        }
    }

    // MARK: - Badges

    private func badgesSection(_ stats: ProgressStats) -> some View {
        let badges = stats.badges
        return VStack(alignment: .leading, spacing: Theme.Space.l) {
            SectionHeader(title: "Badges") {
                Text("\(badges.filter(\.earned).count)/\(badges.count)")
                    .font(Theme.bodyFont).monospacedDigit().foregroundStyle(Theme.textSecondary)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Space.m),
                                     count: typeSize.isAccessibilitySize ? 2 : 3),
                      spacing: Theme.Space.m) {
                ForEach(Array(badges.enumerated()), id: \.element.id) { index, badge in
                    Button {
                        Haptics.tap()
                        selectedBadge = badge
                    } label: { BadgeTile(badge: badge) }
                        .buttonStyle(PressableStyle())
                }
            }
        }
    }

    // MARK: - Personal bests

    @ViewBuilder
    private func bestsSection(_ stats: ProgressStats) -> some View {
        let done = Exercise.allCases.filter { stats.total($0) > 0 }
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            SectionHeader("Personal bests")
            Card(padding: Theme.Space.l) {
                if done.isEmpty {
                    EmptyStateView(symbol: "trophy.fill", title: "No records yet",
                                   message: "Finish a workout and your best day for each exercise shows up here.") {
                        EmptyView()
                    }
                } else {
                    VStack(spacing: Theme.Space.l) {
                        ForEach(Array(done.enumerated()), id: \.element) { index, exercise in
                            if index > 0 { Divider().overlay(Theme.hairline) }
                            HStack(spacing: Theme.Space.m) {
                                IconBadge(symbol: exercise.symbolName, size: 28)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(exercise.displayName).font(Theme.bodyFont).foregroundStyle(Theme.textPrimary)
                                    Text("\(exercise.amountText(stats.total(exercise))) all time")
                                        .font(Theme.captionFont).foregroundStyle(Theme.textSecondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 0) {
                                    Text(exercise.isTimed ? exercise.amountText(stats.bestDay(exercise)) : "\(stats.bestDay(exercise))")
                                        .font(Theme.bodyBold).monospacedDigit().foregroundStyle(Theme.textPrimary)
                                    Text("best day").font(Theme.captionFont).foregroundStyle(Theme.textSecondary)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/// A badge in the grid: bright when earned, a progress ring when not.
struct BadgeTile: View {
    let badge: Badge
    @State private var drawn = false

    var body: some View {
        VStack(spacing: Theme.Space.s) {
            ZStack {
                Circle().stroke(Theme.raised, lineWidth: 4)
                Circle()
                    .trim(from: 0, to: drawn ? badge.fraction : 0)
                    .stroke(badge.earned ? Theme.warning : Theme.chalk.opacity(0.4),
                            style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: badge.symbol)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(badge.earned ? Theme.warning : Theme.textSecondary.opacity(0.6))
                    .symbolEffect(.bounce, value: drawn && badge.earned)
            }
            .frame(width: 56, height: 56)
            Text(badge.title)
                .font(Theme.captionBold)
                .foregroundStyle(badge.earned ? Theme.textPrimary : Theme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.vertical, Theme.Space.l)
        .padding(.horizontal, Theme.Space.s)
        .frame(maxWidth: .infinity)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
            .strokeBorder(Theme.hairline, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(badge.title) badge")
        .accessibilityValue(badge.earned ? "Earned" : "\(badge.progress.formatted()) of \(badge.goal.formatted())")
        .onAppear {
            guard !drawn else { return }
            withAnimation(.easeOut(duration: 0.9).delay(0.4)) { drawn = true }
        }
    }
}

struct BadgeDetail: View {
    let badge: Badge

    var body: some View {
        ZStack {
            content
            if badge.earned {
                ConfettiBurst(fireOnAppear: true, count: 60, power: 0.6, origin: UnitPoint(x: 0.5, y: 0.35))
            }
        }
        .onAppear { if badge.earned { Haptics.success() } }
    }

    private var content: some View {
        VStack(spacing: Theme.Space.xl) {
            ZStack {
                BadgeTile(badge: badge).frame(width: 120)
                    .popIn()
            }
            VStack(spacing: Theme.Space.s) {
                Text(badge.earned ? "Earned" : "In progress").font(Theme.titleFont).foregroundStyle(Theme.textPrimary)
                Text(badge.detail).font(Theme.bodyFont).foregroundStyle(Theme.textBody)
                if !badge.earned {
                    Text("\(badge.progress.formatted()) of \(badge.goal.formatted())")
                        .font(Theme.captionFont).monospacedDigit().foregroundStyle(Theme.textSecondary)
                    MiniBar(progress: badge.fraction).frame(width: 200)
                }
            }
        }
        .padding(Theme.Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .appBackground()
        .preferredColorScheme(.dark)
    }
}

extension DayRecord {
    /// Minutes earned that day; for days saved before this was recorded, worked out from reps.
    var minutesOrEstimate: Double {
        minutesEarned ?? reps.reduce(0) { sum, entry in
            sum + Double(entry.value) * (Exercise(rawValue: entry.key)?.minutesPerRep ?? 0)
        }
    }
}
