import Combine
import SwiftUI

@main
struct RepUnlockApp: App {
    @StateObject private var store: BankStore
    @StateObject private var screenTime: ScreenTimeController
    @StateObject private var health: HealthSync
    @StateObject private var friends: FriendsStore
    @StateObject private var router = AppRouter()

    init() {
        let screenTime = ScreenTimeController()
        _screenTime = StateObject(wrappedValue: screenTime)
        let store = BankStore(screenTime: screenTime)
        _store = StateObject(wrappedValue: store)
        // Made here, not lazily by the view, so it's listening when Health wakes the app in the background.
        let health = HealthSync(store: store)
        _health = StateObject(wrappedValue: health)
        _friends = StateObject(wrappedValue: FriendsStore(store: store))
        Theme.applyRoundedUIKitFonts()
    }
    @Environment(\.scenePhase) private var scenePhase

    /// Re-checks once a minute so the midnight reset, focus hours and emergency timer stay current.
    private let ticker = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(screenTime)
                .environmentObject(router)
                .environmentObject(health)
                .environmentObject(friends)
                .onReceive(ticker) { _ in
                    store.refresh()
                    Task { await health.sync() }
                }
                .onOpenURL { router.open($0) }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            store.refresh()
            Task { await health.sync() }
            Task { await friends.refresh() }
            Task {
                await Reminders.refreshPermission()
                store.rescheduleReminders()
            }
        }
        .onChange(of: screenTime.status) { _, _ in store.refresh() }
    }
}

/// A workout to open. No exercise means automatic: whatever you do is recognized.
struct WorkoutRequest: Identifiable, Equatable {
    let id = UUID()
    var exercise: Exercise?
}

/// Which tab is showing, and a workout to start (from the widget).
@MainActor
final class AppRouter: ObservableObject {
    enum Tab: Hashable { case today, progress, friends, settings }

    @Published var tab = Tab.today
    @Published var workoutToStart: WorkoutRequest?
    /// An invite code from a link, waiting to be joined on the Friends tab.
    @Published var joinCode: String?

    /// repunlock://workout starts an automatic workout, repunlock://workout/pushup only push-ups.
    /// repunlock://join/CODE joins a friend's leaderboard. repunlock://today just opens the app.
    func open(_ url: URL) {
        guard url.scheme == "repunlock" else { return }
        if url.host == "join" {
            tab = .friends
            joinCode = url.pathComponents.dropFirst().first
            return
        }
        tab = .today
        if url.host == "workout" {
            workoutToStart = WorkoutRequest(exercise: url.pathComponents.dropFirst().first.flatMap(Exercise.init(rawValue:)))
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var router: AppRouter

    var body: some View {
        TabView(selection: $router.tab) {
            HomeView()
                .tabItem { Label("Today", systemImage: "flame.fill") }
                .tag(AppRouter.Tab.today)
            ProgressTabView()
                .tabItem { Label("Progress", systemImage: "chart.bar.fill") }
                .tag(AppRouter.Tab.progress)
            FriendsView()
                .tabItem { Label("Friends", systemImage: "person.2.fill") }
                .tag(AppRouter.Tab.friends)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                .tag(AppRouter.Tab.settings)
        }
        .tint(Theme.accent)
        // SF Rounded everywhere, including rows, toggles and buttons that don't set a font.
        .fontDesign(.rounded)
        // Unstyled text (toggle, stepper and picker labels) gets the app's medium rounded body, not regular.
        .font(Theme.bodyFont)
        .preferredColorScheme(.dark)
    }
}
