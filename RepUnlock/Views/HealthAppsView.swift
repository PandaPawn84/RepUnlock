import SwiftUI

/// A fitness app that can share with Apple Health, and where its switch is.
struct HealthApp: Identifiable {
    let name: String
    let symbol: String
    let steps: String
    /// Text to look for in Health's source names.
    let matches: [String]
    var id: String { name }

    static let all = [
        HealthApp(name: "Strava", symbol: "figure.run",
                  steps: "In Strava, open Settings > Manage Apps and Devices > Health, then turn on Send to Health.",
                  matches: ["strava"]),
        HealthApp(name: "Garmin Connect", symbol: "applewatch",
                  steps: "In Garmin Connect, open More > Settings > Connected Apps > Apple Health, then allow Steps and Workouts.",
                  matches: ["garmin", "connect"]),
        HealthApp(name: "Fitbit (Google Health)", symbol: "waveform.path.ecg",
                  steps: "In Google Health, tap your profile icon, then Partner Apps > Apple Health.",
                  matches: ["fitbit", "google health"]),
        HealthApp(name: "Nike Run Club", symbol: "shoe",
                  steps: "In Nike Run Club, open Settings and connect Apple Health, then allow Workouts.",
                  matches: ["nike"]),
        HealthApp(name: "adidas Running", symbol: "figure.run.circle",
                  steps: "In adidas Running, open Profile > Settings > Partner Accounts, then turn on Apple Health.",
                  matches: ["adidas", "runtastic"]),
        HealthApp(name: "Another app", symbol: "plus",
                  steps: "Any app that saves steps or running workouts to Apple Health works. Look for Apple Health in its settings.",
                  matches: []),
    ]

    func isSending(_ sources: [String]) -> Bool {
        sources.contains { source in matches.contains { source.localizedCaseInsensitiveContains($0) } }
    }
}

struct HealthAppsView: View {
    @EnvironmentObject private var store: BankStore
    @EnvironmentObject private var health: HealthSync
    @State private var connecting = false

    private var state: BankState { store.state }

    var body: some View {
        Form {
            if health.isConnected { todaySection } else { connectSection }
            appsSection
            if health.isConnected { disconnectSection }
            #if targetEnvironment(simulator)
            if health.isConnected { simulatorSection }
            #endif
        }
        .scrollContentBackground(.hidden)
        .appBackground()
        .navigationTitle("Steps and runs")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: health.isConnected) {
            await health.sync()
            await health.loadSources()
        }
    }

    // MARK: - Connect

    private var connectSection: some View {
        Section {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                rate("figure.walk", "1,000 steps", "\(HealthRules.minutesPerBlock) min")
                rate("figure.run", "1 mile run", "\(HealthRules.minutesPerMile) min")
                Button("Connect Apple Health") {
                    connecting = true
                    Task {
                        await health.connect()
                        connecting = false
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(connecting)
                if let problem = health.problem {
                    Text(problem).font(Theme.captionFont).foregroundStyle(Theme.warning)
                }
            }
            .padding(.vertical, Theme.Space.s)
            .listRowBackground(Theme.surface)
        } footer: {
            footer("RepUnlock only reads steps and workouts. Nothing leaves your phone.")
        }
    }

    private func rate(_ symbol: String, _ title: String, _ value: String) -> some View {
        HStack(spacing: Theme.Space.m) {
            IconBadge(symbol: symbol, size: 28)
            Text(title).font(Theme.bodyFont).foregroundStyle(Theme.textPrimary)
            Spacer()
            Text(value).font(Theme.bodyBold).foregroundStyle(Theme.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Today

    private var todaySection: some View {
        Section {
            total("figure.walk", "Steps", state.stepsToday.formatted(),
                  earned: HealthRules.minutes(steps: state.stepsToday, milesRun: 0))
            total("figure.run", "Miles run", state.milesRunToday.formatted(.number.precision(.fractionLength(2)).rounded(rule: .down)),
                  earned: HealthRules.minutes(steps: 0, milesRun: state.milesRunToday))
        } header: {
            Text("Today").eyebrow()
        } footer: {
            if health.hasSynced && state.healthSteps == 0 && health.sources.isEmpty {
                footer("Nothing to read yet. If that looks wrong, open the Health app, tap your picture, then Apps > RepUnlock and turn everything on.")
            } else {
                footer("\(HealthRules.minutesPerBlock) min per 1,000 steps and \(HealthRules.minutesPerMile) per mile run. Steps taken while running count too.")
            }
        }
    }

    private func total(_ symbol: String, _ title: String, _ value: String, earned: Int) -> some View {
        HStack(spacing: Theme.Space.m) {
            IconBadge(symbol: symbol, size: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(Theme.bodyFont).foregroundStyle(Theme.textPrimary)
                Text(value).font(Theme.captionFont).monospacedDigit().foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Text("\(earned) min").font(Theme.bodyBold).monospacedDigit()
                .foregroundStyle(earned > 0 ? Theme.accent : Theme.textSecondary)
                .contentTransition(.numericText())
        }
        .animation(.snappy, value: earned)
        .padding(.vertical, Theme.Space.xs)
        .listRowBackground(Theme.surface)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Apps

    private var appsSection: some View {
        Section {
            ForEach(HealthApp.all) { app in
                DisclosureGroup {
                    Text(app.steps).font(Theme.captionFont).foregroundStyle(Theme.textBody)
                } label: {
                    HStack(spacing: Theme.Space.m) {
                        IconBadge(symbol: app.symbol, size: 28)
                        Text(app.name).font(Theme.bodyFont).foregroundStyle(Theme.textPrimary)
                        Spacer()
                        if app.isSending(health.sources) {
                            Text("Sending").font(Theme.captionBold).foregroundStyle(Theme.accent)
                        }
                    }
                }
                .tint(Theme.textSecondary)
                .listRowBackground(Theme.surface)
            }
        } header: {
            Text("Add your apps").eyebrow()
        } footer: {
            footer("They share through Apple Health, so a run saved by two apps counts once. Entries typed in by hand don't count.")
        }
    }

    private var disconnectSection: some View {
        Section {
            Button("Disconnect Apple Health") { health.disconnect() }
                .font(Theme.bodyFont)
                .foregroundStyle(Theme.danger)
                .listRowBackground(Theme.surface)
        } footer: {
            footer("Minutes already earned today stay")
        }
    }

    #if targetEnvironment(simulator)
    private var simulatorSection: some View {
        Section {
            Button("Add 1,500 steps") { Task { await health.simulatorAdd(steps: 1500) } }
            Button("Add a 1.2 mile run") { Task { await health.simulatorAddRun(miles: 1.2) } }
        } header: {
            Text("Simulator testing").eyebrow()
        }
        .listRowBackground(Theme.surface)
    }
    #endif

    private func footer(_ text: String) -> some View {
        Text(text).font(Theme.captionFont).foregroundStyle(Theme.textSecondary)
    }
}
