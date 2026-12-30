import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: BankStore
    @EnvironmentObject private var screenTime: ScreenTimeController
    @EnvironmentObject private var health: HealthSync
    @State private var draftCap = BankRules.defaultCap
    @State private var confirmingEmergency = false
    @State private var choosingApps = false
    @State private var confirmingDeletionLock = false
    @State private var confirmingClearHistory = false
    @State private var draftGoal = 0
    @State private var perDayCaps = false
    @State private var draftDayCaps = Array(repeating: BankRules.defaultCap, count: 7)
    @State private var editingWindow: FocusWindow?
    @State private var dailyReminder = Reminders.dailyEnabled
    @State private var reminderTime = Date.now
    @State private var shieldNudge = Reminders.shieldNudgeEnabled && Reminders.notificationsAllowed
    @State private var notificationsDenied = false

    private var state: BankState { store.state }

    var body: some View {
        NavigationStack {
            Form {
                blockedAppsSection
                healthSection
                goalSection
                capSection
                focusSection
                remindersSection
                emergencySection
                deletionSection
                rulesSection
                historySection
                #if targetEnvironment(simulator)
                simulatorSection
                #endif
            }
            .scrollContentBackground(.hidden)
            .appBackground()
            .alert("Clear all workout history?", isPresented: $confirmingClearHistory) {
                Button("Cancel", role: .cancel) {}
                Button("Clear history", role: .destructive) {
                    Haptics.thump()
                    store.clearWorkoutHistory()
                }
            } message: {
                Text("Deletes your streak, badges, charts, and today's reps, steps and runs. Today's minutes go back to 0, so your apps lock until you earn more. This can't be undone.")
            }
            // Buttons that appear as you change a number slide in instead of popping.
            .animation(.snappy, value: draftCap)
            .animation(.snappy, value: draftGoal)
            .animation(.snappy, value: dailyReminder)
            .sensoryFeedback(.selection, trigger: draftCap)
            .sensoryFeedback(.selection, trigger: draftGoal)
            .navigationTitle("Settings")
            .sheet(isPresented: $choosingApps) { BlockedAppsPicker() }
            .onAppear {
                draftCap = state.pendingCap ?? state.dailyCap
                draftGoal = state.pendingGoalMinutes ?? state.goalMinutes
                perDayCaps = state.capByWeekday != nil
                draftDayCaps = state.capByWeekday ?? Array(repeating: draftCap, count: 7)
                reminderTime = Calendar.current.date(byAdding: .minute, value: Reminders.dailyMinute,
                                                     to: Calendar.current.startOfDay(for: .now)) ?? .now
            }
            .sheet(item: $editingWindow) { window in
                FocusWindowEditor(window: window,
                                  isNew: !state.plannedFocusWindows.contains { $0.id == window.id }) { saved in
                    var windows = state.plannedFocusWindows
                    if let index = windows.firstIndex(where: { $0.id == window.id }) {
                        // An edited window gets a new identity, so today's version keeps running until tomorrow.
                        var copy = saved
                        copy.id = UUID()
                        windows[index] = copy
                    } else {
                        windows.append(saved)
                    }
                    store.setFocusWindows(windows)
                }
            }
        }
    }

    // MARK: - Blocked apps

    private var blockedAppsSection: some View {
        Section {
            if screenTime.isApproved {
                Button {
                    choosingApps = true
                } label: {
                    row(symbol: "app.badge.checkmark", tint: Theme.accent,
                        title: state.blockedAppIDs.isEmpty ? "Choose apps to block" : "Change blocked apps",
                        trailing: state.blockedAppIDs.isEmpty ? nil : "\(state.blockedAppIDs.count)")
                }
                .listRowBackground(Theme.surface)
                ForEach(state.blockedAppIDs, id: \.self) { id in
                    BlockedItemRow(id: id, state: state)
                        .padding(.vertical, Theme.Space.xs)
                        .listRowBackground(Theme.surface)
                }
            } else {
                ScreenTimeAccessPrompt()
                    .padding(.vertical, Theme.Space.l)
                    .listRowBackground(Theme.surface)
            }
        } header: {
            header("Your apps")
        } footer: {
            footer("Added apps lock now. Removed apps unlock tomorrow.")
        }
    }

    // MARK: - Steps and runs

    private var healthSection: some View {
        Section {
            NavigationLink { HealthAppsView() } label: {
                row(symbol: "figure.walk", tint: Theme.accent, title: "Apple Health, Strava and more",
                    trailing: health.isConnected ? "On" : nil)
            }
            .listRowBackground(Theme.surface)
        } header: {
            header("Steps and runs")
        } footer: {
            footer("Earn \(HealthRules.minutesPerBlock) min per 1,000 steps and \(HealthRules.minutesPerMile) per mile run")
        }
    }

    // MARK: - Daily cap

    private var capSection: some View {
        Section {
            Toggle(isOn: $perDayCaps.animation()) {
                row(symbol: "calendar", tint: Theme.accent, title: "Different cap by day")
                    .symbolEffect(.bounce, value: perDayCaps)
            }
            .tint(Theme.accent)
            .listRowBackground(Theme.surface)

            if perDayCaps {
                dayCapRows
            } else {
                uniformCapRows
            }
        } header: {
            header("Daily cap")
        } footer: {
            footer("Most minutes each app can earn per day")
        }
    }

    private static let weekdayNames = Calendar.current.weekdaySymbols

    @ViewBuilder
    private var dayCapRows: some View {
        let todayIndex = Calendar.current.component(.weekday, from: .now) - 1
        ForEach(0..<7, id: \.self) { index in
            HStack {
                Text(Self.weekdayNames[index]).font(Theme.bodyFont).foregroundStyle(Theme.textPrimary)
                if index == todayIndex {
                    Pill(text: "Today")
                }
                Spacer()
                Text("\(draftDayCaps[index]) min").font(Theme.bodyBold).monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
                Stepper("", value: $draftDayCaps[index], in: BankRules.capRange, step: BankRules.capStep).labelsHidden()
            }
            .listRowBackground(Theme.surface)
        }
        if draftDayCaps != state.capByWeekday {
            Button("Save day caps") { store.setCapSchedule(draftDayCaps) }
                .buttonStyle(PrimaryButtonStyle())
                .listRowBackground(Theme.surface)
            if draftDayCaps[todayIndex] > state.dailyCap {
                Text("Raises apply tomorrow. Today: \(state.dailyCap) min.")
                    .font(Theme.captionFont).foregroundStyle(Theme.textSecondary)
                    .listRowBackground(Theme.surface)
            }
        }
    }

    @ViewBuilder
    private var uniformCapRows: some View {
            HStack {
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(draftCap)")
                        .font(Theme.heroFont)
                        .foregroundStyle(Theme.textPrimary)
                        .contentTransition(.numericText())
                        .animation(.snappy, value: draftCap)
                    Text("minutes per app, per day")
                        .font(Theme.captionFont)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Stepper("Daily cap", value: $draftCap, in: BankRules.capRange, step: BankRules.capStep)
                    .labelsHidden()
            }
            .padding(.vertical, Theme.Space.s)
            .listRowBackground(Theme.surface)

            if draftCap < state.dailyCap {
                Button("Lower cap to \(draftCap) min now") { store.setCap(draftCap) }
                    .buttonStyle(PrimaryButtonStyle())
                    .listRowBackground(Theme.surface)
            } else if draftCap > state.dailyCap && draftCap != state.pendingCap {
                Button("Raise to \(draftCap) min starting tomorrow") { store.setCap(draftCap) }
                    .buttonStyle(SecondaryButtonStyle())
                    .listRowBackground(Theme.surface)
            }
            if let pending = state.pendingCap {
                Label("\(pending) min starting tomorrow", systemImage: "calendar")
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.textSecondary)
                    .listRowBackground(Theme.surface)
            }
            if state.capByWeekday != nil {
                Button("Use \(draftCap) min every day") { store.setCap(draftCap) }
                    .buttonStyle(SecondaryButtonStyle())
                    .listRowBackground(Theme.surface)
            }
    }

    // MARK: - Daily goal

    private var goalSection: some View {
        Section {
            HStack {
                VStack(alignment: .leading, spacing: 0) {
                    Text(draftGoal == 0 ? "Off" : "\(draftGoal)")
                        .font(Theme.heroFont)
                        .foregroundStyle(Theme.textPrimary)
                        .contentTransition(.numericText())
                        .animation(.snappy, value: draftGoal)
                    Text(draftGoal == 0 ? "no minimum" : "minutes to earn before anything unlocks")
                        .font(Theme.captionFont)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Stepper("Daily goal", value: $draftGoal, in: BankRules.goalRange, step: BankRules.goalStep)
                    .labelsHidden()
            }
            .padding(.vertical, Theme.Space.s)
            .listRowBackground(Theme.surface)

            if draftGoal > state.goalMinutes {
                Button("Set goal to \(draftGoal) min now") { store.setGoal(draftGoal) }
                    .buttonStyle(PrimaryButtonStyle())
                    .listRowBackground(Theme.surface)
            } else if draftGoal < state.goalMinutes && draftGoal != state.pendingGoalMinutes {
                Button(draftGoal == 0 ? "Turn off starting tomorrow" : "Lower to \(draftGoal) min starting tomorrow") {
                    store.setGoal(draftGoal)
                }
                .buttonStyle(SecondaryButtonStyle())
                .listRowBackground(Theme.surface)
            }
            if let pending = state.pendingGoalMinutes {
                Label(pending == 0 ? "Goal turns off tomorrow" : "Goal changes to \(pending) min tomorrow", systemImage: "calendar")
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.textSecondary)
                    .listRowBackground(Theme.surface)
            }
        } header: {
            header("Daily goal")
        } footer: {
            footer("All apps stay locked until you earn this much today")
        }
    }

    // MARK: - Focus hours

    private var focusSection: some View {
        Section {
            ForEach(state.plannedFocusWindows) { window in
                Button { editingWindow = window } label: {
                    HStack(spacing: Theme.Space.m) {
                        IconBadge(symbol: "moon.fill", size: 28)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(window.name).font(Theme.bodyFont).foregroundStyle(Theme.textPrimary)
                            Text("\(FocusWindowEditor.timeText(window.startMinute))–\(FocusWindowEditor.timeText(window.endMinute)) · \(FocusWindowEditor.daysText(window.weekdays))")
                                .font(Theme.captionFont).foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                        if state.activeFocusWindow(at: .now)?.id == window.id {
                            Pill(text: "On now", tint: Theme.warning)
                        }
                    }
                }
                .listRowBackground(Theme.surface)
            }
            .onDelete { offsets in
                var windows = state.plannedFocusWindows
                windows.remove(atOffsets: offsets)
                store.setFocusWindows(windows)
            }

            if state.plannedFocusWindows.count < BankRules.maxFocusWindows {
                Button {
                    editingWindow = FocusWindow(name: "Bedtime", startMinute: 22 * 60, endMinute: 7 * 60)
                } label: {
                    row(symbol: "plus", tint: Theme.accent, title: "Add focus hours")
                }
                .listRowBackground(Theme.surface)
            }
            if state.pendingFocusWindows != nil {
                Label("Removals and edits apply tomorrow", systemImage: "calendar")
                    .font(Theme.captionFont).foregroundStyle(Theme.textSecondary)
                    .listRowBackground(Theme.surface)
            }
        } header: {
            header("Focus hours")
        } footer: {
            footer("All apps stay locked during these times, like school or bedtime")
        }
    }

    // MARK: - Reminders

    private var remindersSection: some View {
        Section {
            Toggle(isOn: $dailyReminder) {
                row(symbol: "bell.fill", tint: Theme.accent, title: "Daily reminder")
                    .symbolEffect(.bounce, value: dailyReminder)
            }
            .tint(Theme.accent)
            .listRowBackground(Theme.surface)
            .onChange(of: dailyReminder) { _, on in
                Task {
                    if on, !(await Reminders.requestPermission()) {
                        notificationsDenied = true
                        dailyReminder = false
                        return
                    }
                    Reminders.dailyEnabled = on
                    store.rescheduleReminders()
                }
            }
            if dailyReminder {
                DatePicker("Remind me at", selection: $reminderTime, displayedComponents: .hourAndMinute)
                    .font(Theme.bodyFont)
                    .listRowBackground(Theme.surface)
                    .onChange(of: reminderTime) { _, time in
                        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
                        Reminders.dailyMinute = (parts.hour ?? 18) * 60 + (parts.minute ?? 0)
                        store.rescheduleReminders()
                    }
            }
            Toggle(isOn: $shieldNudge) {
                row(symbol: "hand.tap.fill", tint: Theme.accent, title: "\"Start a workout\" on block screen")
            }
            .tint(Theme.accent)
            .listRowBackground(Theme.surface)
            .onChange(of: shieldNudge) { _, on in
                Task {
                    if on, !(await Reminders.requestPermission()) {
                        notificationsDenied = true
                        shieldNudge = false
                        return
                    }
                    Reminders.shieldNudgeEnabled = on
                }
            }
            if notificationsDenied {
                Button("Notifications are off. Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .font(Theme.captionBold)
                .foregroundStyle(Theme.warning)
                .listRowBackground(Theme.surface)
            }
        } header: {
            header("Reminders")
        } footer: {
            footer("Reminders skip days you've already worked out")
        }
    }

    // MARK: - Emergency unlock

    private var emergencySection: some View {
        Section {
            Button {
                confirmingEmergency = true
            } label: {
                row(symbol: state.emergencyUsedToday ? "lock.fill" : "lock.open.fill",
                    tint: state.emergencyUsedToday ? Theme.textSecondary : Theme.danger,
                    title: state.emergencyUsedToday ? "Used today" : "Unlock everything for \(BankRules.emergencyMinutes) min",
                    titleColor: state.emergencyUsedToday ? Theme.textSecondary : Theme.danger)
            }
            .disabled(state.emergencyUsedToday)
            .listRowBackground(Theme.surface)
            .confirmationDialog("Use your emergency unlock?", isPresented: $confirmingEmergency, titleVisibility: .visible) {
                Button("Unlock for \(BankRules.emergencyMinutes) minutes", role: .destructive) {
                    store.useEmergencyUnlock()
                }
            } message: {
                Text("All apps open for \(BankRules.emergencyMinutes) min. Tomorrow's first \(BankRules.emergencyMinutes) min of reps pay it back.")
            }
        } header: {
            header("Emergency unlock")
        } footer: {
            footer("Once a day. Borrows \(BankRules.emergencyMinutes) min from tomorrow.")
        }
    }

    // MARK: - Deletion protection

    private var deletionSection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { state.preventAppDeletion && !state.pendingAllowAppDeletion },
                set: { on in
                    if on { confirmingDeletionLock = true } else { store.setPreventAppDeletion(false) }
                })) {
                row(symbol: "trash.slash.fill", tint: Theme.warning, title: "Prevent deleting apps")
            }
            .tint(Theme.accent)
            .disabled(!screenTime.isApproved)
            .listRowBackground(Theme.surface)
            .confirmationDialog("Prevent deleting apps?", isPresented: $confirmingDeletionLock, titleVisibility: .visible) {
                Button("Turn on") { store.setPreventAppDeletion(true) }
            } message: {
                Text("No app can be deleted, including RepUnlock. Turning it off applies tomorrow.")
            }
            if state.pendingAllowAppDeletion {
                Label("Deleting allowed again tomorrow", systemImage: "calendar")
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.textSecondary)
                    .listRowBackground(Theme.surface)
            }
        } header: {
            header("Stay locked in")
        } footer: {
            footer("Blocks deleting RepUnlock and every other app")
        }
    }

    // MARK: - History

    private var historySection: some View {
        Section {
            Button {
                confirmingClearHistory = true
            } label: {
                row(symbol: "trash", tint: Theme.danger, title: "Clear workout history", titleColor: Theme.danger)
            }
            .listRowBackground(Theme.surface)
        } header: {
            header("Workout history")
        } footer: {
            footer("Your settings and chosen apps stay")
        }
    }

    // MARK: - Rules

    private var rulesSection: some View {
        Section {
            ruleRow("plus.circle.fill", "1 min per push-up, pull-up or burpee. ½ per squat, lunge or sit-up. ¼ per jumping jack. 1 per 30 s of plank.")
            ruleRow("figure.walk", "\(HealthRules.minutesPerBlock) min per 1,000 steps. \(HealthRules.minutesPerMile) min per mile run.")
            ruleRow("square.stack.3d.up", "Each extra kind of camera exercise adds +10% to rep minutes, up to +30%.")
            ruleRow("hourglass", "Minutes drain only while you use the app.")
            ruleRow("moon.stars.fill", "Resets at midnight. Unused minutes are lost.")
            ruleRow("calendar", "Anything that loosens the rules waits until tomorrow.")
            ruleRow("exclamationmark.shield.fill", "Turning off Screen Time access breaks your streak.")
        } header: {
            header("How it works")
        }
    }

    private func ruleRow(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            Image(systemName: symbol)
                .font(.system(size: Theme.Size.body, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 28)
            Text(text)
                .font(Theme.captionFont)
                .foregroundStyle(Theme.textBody)
        }
        .padding(.vertical, Theme.Space.xs)
        .listRowBackground(Theme.surface)
    }

    #if targetEnvironment(simulator)
    /// The simulator has no camera, so this lets you test the minute bank. Not shown on a real phone.
    private var simulatorSection: some View {
        Section {
            ForEach(Exercise.allCases) { exercise in
                Button("Add 5 \(exercise.displayName.lowercased())") {
                    store.simulatorAddReps(exercise, count: 5)
                }
                .listRowBackground(Theme.surface)
            }
        } header: {
            header("Simulator testing")
        }
    }
    #endif

    // MARK: - Building blocks

    private func row(symbol: String, tint: Color, title: String, titleColor: Color = Theme.textPrimary,
                     trailing: String? = nil) -> some View {
        HStack(spacing: Theme.Space.m) {
            IconBadge(symbol: symbol, tint: tint, size: 28)
            Text(title).font(Theme.bodyFont).foregroundStyle(titleColor)
            Spacer()
            if let trailing {
                Text(trailing).font(Theme.bodyFont).foregroundStyle(Theme.textSecondary).monospacedDigit()
            }
        }
    }

    private func header(_ text: String) -> some View {
        Text(text)
            .eyebrow()
    }

    private func footer(_ text: String) -> some View {
        Text(text)
            .font(Theme.captionFont)
            .foregroundStyle(Theme.textSecondary)
    }
}
