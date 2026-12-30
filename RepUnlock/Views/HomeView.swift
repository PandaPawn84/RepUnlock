import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var store: BankStore
    @EnvironmentObject private var screenTime: ScreenTimeController
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var health: HealthSync
    @State private var workout: WorkoutRequest?
    @State private var choosingApps = false
    @State private var ringReady = false
    @State private var streakBounce = 0
    @State private var confetti = 0
    @State private var showGoalToast = false
    @AppStorage("goalCelebratedDay") private var goalCelebratedDay = ""
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The ring grows with Text Size (up to a point) so its number and label stay inside it.
    @ScaledMetric(relativeTo: .largeTitle) private var ringSize: CGFloat = 168

    private var state: BankState { store.state }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xxl) {
                    header.entrance(0)
                    alerts.entrance(1)
                    heroCard.entrance(2)
                    startButton.entrance(3)
                    setupCard.entrance(4)
                }
                .padding(.horizontal, Theme.Space.l)
                .padding(.top, Theme.Space.s)
                .padding(.bottom, Theme.Space.xxxl)
            }
            .scrollIndicators(.hidden)
            .statusBarFade()
            .appBackground()
            .toolbar(.hidden, for: .navigationBar)
            .overlay(alignment: .top) {
                if showGoalToast { goalToast }
            }
            .overlay { ConfettiBurst(trigger: confetti).ignoresSafeArea() }
        }
        .fullScreenCover(item: $workout) { request in
            WorkoutView(exercise: request.exercise)
        }
        .sheet(isPresented: $choosingApps) { BlockedAppsPicker() }
        .onChange(of: workout) { _, request in
            if request == nil { celebrateGoalIfJustMet() }
        }
        // Steps and runs can meet the goal while the app is open.
        .onChange(of: state.goalMet) { _, met in
            if met, workout == nil { celebrateGoalIfJustMet() }
        }
        .onChange(of: router.workoutToStart) { _, request in
            guard let request else { return }
            workout = request
            router.workoutToStart = nil
        }
        .onAppear {
            Task {
                try? await Task.sleep(for: .seconds(0.25))
                ringReady = true
                streakBounce += 1
            }
            celebrateGoalIfJustMet()
            if let request = router.workoutToStart {
                workout = request
                router.workoutToStart = nil
            }
        }
    }

    // MARK: - Goal celebration

    /// The first time each day the goal is met, throw confetti and say the apps are open.
    private func celebrateGoalIfJustMet() {
        guard state.goalMinutes > 0, state.goalMet else { return }
        let today = Date.now.formatted(.iso8601.year().month().day())
        guard goalCelebratedDay != today else { return }
        goalCelebratedDay = today
        Task {
            try? await Task.sleep(for: .seconds(0.6))
            Haptics.success()
            confetti += 1
            withAnimation(Motion.pop) { showGoalToast = true }
            try? await Task.sleep(for: .seconds(3.5))
            withAnimation(.easeOut(duration: 0.3)) { showGoalToast = false }
        }
    }

    private var goalToast: some View {
        HStack(spacing: Theme.Space.m) {
            Image(systemName: "lock.open.fill")
                .font(.system(size: Theme.Size.body, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .symbolEffect(.bounce, value: showGoalToast)
            Text("Goal met · apps open")
                .font(Theme.bodyBold)
                .foregroundStyle(Theme.textPrimary)
        }
        .padding(.horizontal, Theme.Space.xl)
        .padding(.vertical, Theme.Space.m)
        .background(Theme.raised, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 1))
        .shadow(color: Theme.shadow, radius: 12, y: 4)
        .padding(.top, Theme.Space.s)
        .transition(.move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.8)))
        .onTapGesture { withAnimation { showGoalToast = false } }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text(Date.now.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                    .font(Theme.titleFont)
                    .tracking(Theme.Tracking.title)
                    .foregroundStyle(Theme.textPrimary)
                Text(statusLine)
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            let streak = state.streak()
            Pill(text: "\(streak)", symbol: "flame.fill", tint: streak > 0 ? Theme.warning : Theme.textSecondary)
                .symbolEffect(.bounce.up, options: .repeat(2), value: streak > 0 ? streakBounce : 0)
                .contentTransition(.numericText())
                .animation(Motion.pop, value: streak)
                .accessibilityLabel("\(streak)-day streak")
        }
    }

    /// One plain line under the date: what today looks like so far.
    private var statusLine: String {
        if !state.activeToday { return "No reps yet today" }
        let reps = state.totalRepsToday
        // Active without reps: a run, or only plank time.
        if reps == 0 { return HealthRules.wholeMiles(state.milesRunToday) > 0 ? "Run logged today" : "Plank logged today" }
        return "\(reps) \(reps == 1 ? "rep" : "reps") logged today"
    }

    // MARK: - Alerts

    @ViewBuilder
    private var alerts: some View {
        let focus = state.activeFocusWindow(at: .now)
        let goalPending = !state.goalMet
        let hasAlert = state.protectionBrokenToday || state.outstandingDebt > 0 || state.isEmergencyActive(at: .now)
            || focus != nil || goalPending
        if hasAlert {
            VStack(spacing: Theme.Space.m) {
                if let focus {
                    Banner(symbol: "moon.fill", tint: Theme.warning) {
                        let end = focus.end(after: .now).map { " until \($0.formatted(date: .omitted, time: .shortened))" } ?? ""
                        Text("**\(focus.name)**\(end). Apps stay locked even with minutes left.")
                    }
                }
                if goalPending {
                    goalCard
                }
                if state.protectionBrokenToday {
                    Banner(symbol: "exclamationmark.shield.fill", tint: Theme.danger) {
                        VStack(alignment: .leading, spacing: Theme.Space.s) {
                            Text("Screen Time access was turned off. Today won't count toward your streak.")
                            if !screenTime.isApproved {
                                Button("Turn it back on") { Task { await screenTime.requestAccess() } }
                                    .font(Theme.bodyBold)
                                    .foregroundStyle(Theme.danger)
                            }
                        }
                    }
                }
                if state.outstandingDebt > 0 {
                    Banner(symbol: "arrow.uturn.backward.circle.fill", tint: Theme.warning) {
                        Text("You owe **\(state.outstandingDebt) min** from an emergency unlock. Reps pay it back first.")
                    }
                }
                emergencyBanner
            }
        }
    }

    /// Daily goal progress, shown until it's met.
    private var goalCard: some View {
        Banner(symbol: "target", tint: Theme.accent) {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text("Daily goal: earn **\(state.goalMinutesLeft) more min** to unlock your apps.")
                MiniBar(progress: state.totalEarnedToday / Double(max(state.goalMinutes, 1)))
            }
        }
    }

    @ViewBuilder
    private var emergencyBanner: some View {
        if let end = state.emergencyEndsAt, end > .now {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                if context.date < end {
                    Banner(symbol: "lock.open.fill", tint: Theme.danger) {
                        HStack {
                            Text("Everything's unlocked")
                            Spacer()
                            Text(end, style: .timer).font(Theme.bodyBold).monospacedDigit()
                                .foregroundStyle(Theme.textPrimary)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Hero

    private var heroCard: some View {
        Card {
            VStack(spacing: Theme.Space.xl) {
                ZStack {
                    // Green backlight behind the dial, brighter as you earn.
                    Circle()
                        .fill(Theme.accent.opacity(state.creditedMinutes > 0 ? 0.2 : 0.07))
                        .blur(radius: 40)
                        .frame(width: ringDiameter - 24, height: ringDiameter - 24)
                    MinuteDial(progress: ringReady ? Double(state.creditedMinutes) / Double(max(state.dailyCap, 1)) : 0,
                               cap: state.dailyCap)
                        .frame(width: ringDiameter, height: ringDiameter)
                        .animation(.smooth(duration: 0.9), value: ringReady)
                        .animation(.smooth(duration: 0.6), value: state.creditedMinutes)
                    VStack(spacing: 0) {
                        // The signature: the lock opens when your apps do.
                        Image(systemName: appsOpen ? "lock.open.fill" : "lock.fill")
                            .font(.system(size: Theme.Size.caption, weight: .semibold))
                            .foregroundStyle(appsOpen ? Theme.accent : Theme.textSecondary)
                            .contentTransition(.symbolEffect(.replace))
                            .animation(Motion.settle, value: appsOpen)
                            .padding(.bottom, Theme.Space.xs)
                        CountUpText(value: state.creditedMinutes, delay: 0.25)
                            .font(Theme.heroFont)
                            .tracking(Theme.Tracking.hero)
                            .foregroundStyle(Theme.textPrimary)
                        Text("of \(state.dailyCap) min")
                            .font(Theme.captionFont)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    // Inside a fixed shape, text stops growing at the largest non-accessibility size.
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(state.creditedMinutes) minutes earned today, out of a \(state.dailyCap) minute cap")
                .accessibilityValue(appsOpen ? "Apps unlocked" : "Apps locked")

                if state.comboMultiplier > 1 {
                    Pill(text: "Combo +\(Int(((state.comboMultiplier - 1) * 100).rounded()))% · \(state.exerciseKindsToday) exercises")
                        .contentTransition(.numericText())
                        .frame(maxWidth: .infinity)
                        .transition(.scale.combined(with: .opacity))
                }

                // Side by side normally; stacked at accessibility text sizes so nothing wraps mid-word.
                let stacked = typeSize.isAccessibilitySize
                let statLayout = stacked ? AnyLayout(VStackLayout(spacing: Theme.Space.l))
                                         : AnyLayout(HStackLayout(spacing: 0))
                statLayout {
                    stat(value: "\(state.totalRepsToday)", label: health.isConnected ? "reps" : "reps today")
                    if !stacked { Divider().frame(height: 32).overlay(Theme.hairline) }
                    if health.isConnected {
                        stat(value: state.stepsToday.formatted(), label: "steps")
                        if !stacked { Divider().frame(height: 32).overlay(Theme.hairline) }
                        stat(value: state.milesRunToday.formatted(.number.precision(.fractionLength(1)).rounded(rule: .down)), label: "miles run")
                    } else {
                        stat(value: "\(state.blockedAppIDs.count)", label: state.blockedAppIDs.count == 1 ? "app" : "apps")
                    }
                }
            }
        }
    }

    private var ringDiameter: CGFloat { min(ringSize, 240) }

    /// True when at least one blocked app has time on it right now.
    private var appsOpen: Bool {
        !state.blockedAppIDs.isEmpty && state.blockedAppIDs.contains { state.lockReason(forApp: $0, at: .now) == nil }
    }

    private func stat(value: String, label: String, tint: Color = Theme.textPrimary) -> some View {
        VStack(spacing: Theme.Space.xs) {
            Text(value).font(Theme.bodyBold).foregroundStyle(tint).monospacedDigit()
                .contentTransition(.numericText())
                .animation(.snappy, value: value)
            Text(label).font(Theme.captionFont).foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Setup

    /// Only when something stops the app from working: Screen Time access, or no apps picked yet.
    /// The full list of apps lives in Settings.
    @ViewBuilder
    private var setupCard: some View {
        if !screenTime.isApproved {
            Card { ScreenTimeAccessPrompt() }
        } else if state.blockedAppIDs.isEmpty {
            Button { choosingApps = true } label: {
                HStack(spacing: Theme.Space.m) {
                    IconBadge(symbol: "app.badge.checkmark", size: 28)
                    Text("Choose apps to lock").font(Theme.bodyBold).foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Image(systemName: "chevron.right").font(Theme.captionBold).foregroundStyle(Theme.textSecondary)
                }
                .padding(Theme.Space.l)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .strokeBorder(Theme.hairline, lineWidth: 1))
            }
            .buttonStyle(PressableStyle())
        }
    }

    // MARK: - Start

    /// The one thing to do here. No exercise to pick: the camera recognizes it.
    private var startButton: some View {
        VStack(spacing: Theme.Space.m) {
            Button {
                Haptics.thump()
                workout = WorkoutRequest()
            } label: {
                Label("Start moving", systemImage: "figure.run")
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .foregroundStyle(Theme.background)
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .background(Theme.accent, in: Capsule())
                    .shadow(color: Theme.accent.opacity(0.45), radius: 20, y: 6)
            }
            .buttonStyle(PressableStyle())
            Text("Any exercise · counting starts after \(ExerciseDetector.repsToRecognize) reps")
                .font(Theme.captionFont)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.top, Theme.Space.s)
    }
}

/// A friendly empty state: icon, title, guidance and an action.
struct EmptyStateView<Action: View>: View {
    let symbol: String
    let title: String
    let message: String
    @ViewBuilder var action: Action

    var body: some View {
        VStack(spacing: Theme.Space.l) {
            IconBadge(symbol: symbol, size: 56)
            VStack(spacing: Theme.Space.s) {
                Text(title).font(Theme.bodyBold).foregroundStyle(Theme.textPrimary)
                Text(message).font(Theme.captionFont).foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            action
        }
        .frame(maxWidth: .infinity)
    }
}
