import Foundation
import HealthKit

/// Reads today's steps and runs from Apple Health and passes them to the bank.
///
/// Apple Health is the one connection: Strava, Garmin, Fitbit, Nike and others write to it,
/// so a run saved by several of them can be recognized and counted once.
/// RepUnlock only reads. Nothing is written to Health or sent anywhere.
@MainActor
final class HealthSync: ObservableObject {
    @Published private(set) var isConnected = UserDefaults.standard.bool(forKey: "healthConnected")
    /// Names of apps and devices that saved steps or workouts in the last 30 days.
    @Published private(set) var sources: [String] = []
    @Published private(set) var hasSynced = false
    @Published private(set) var problem: String?

    private let store: BankStore
    private let health = HKHealthStore()
    private var observers: [HKObserverQuery] = []

    private let steps = HKQuantityType(.stepCount)
    private let distance = HKQuantityType(.distanceWalkingRunning)
    private let workouts = HKObjectType.workoutType()

    init(store: BankStore) {
        self.store = store
        // Runs at every launch, including when Health wakes the app in the background.
        if isConnected { startObserving() }
    }

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    func connect() async {
        problem = nil
        guard isAvailable else {
            problem = "Apple Health isn't available on this device."
            return
        }
        do {
            try await health.requestAuthorization(toShare: writeTypes, read: [steps, distance, workouts])
            setConnected(true)
            startObserving()
            await sync()
        } catch {
            problem = "Couldn't connect to Apple Health. \(error.localizedDescription)"
        }
    }

    /// Stops reading. Minutes already earned today stay.
    func disconnect() {
        observers.forEach(health.stop)
        observers = []
        health.disableAllBackgroundDelivery { _, _ in }
        sources = []
        hasSynced = false
        setConnected(false)
    }

    private func setConnected(_ on: Bool) {
        isConnected = on
        UserDefaults.standard.set(on, forKey: "healthConnected")
    }

    // MARK: - Reading

    /// Reads today's totals. Fails quietly while the phone is locked, when Health can't be read;
    /// the next sync picks it up.
    func sync() async {
        guard isConnected else { return }
        let day = Calendar.current.startOfDay(for: .now)
        let count = try? await stepCount(since: day)
        let runs = try? await runSamples(since: day)
        // Disconnecting while a read was under way wins.
        guard isConnected, count != nil || runs != nil else { return }
        store.noteHealth(steps: count ?? 0,
                         milesRun: HealthRules.metersRun(runs ?? []) / HealthRules.metersPerMile,
                         day: day)
        hasSynced = true
    }

    /// Entries typed in by hand don't count.
    private func recorded(since day: Date) -> NSPredicate {
        NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: day, end: nil, options: .strictStartDate),
            NSPredicate(format: "metadata.%K != YES", HKMetadataKeyWasUserEntered),
        ])
    }

    /// Health merges overlapping steps from a phone and a watch, so they aren't doubled.
    private func stepCount(since day: Date) async throws -> Int {
        let query = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: steps, predicate: recorded(since: day)), options: .cumulativeSum)
        do {
            let total = try await query.result(for: health)?.sumQuantity()?.doubleValue(for: .count())
            return Int(total ?? 0)
        } catch let error as HKError where error.code == .errorNoData {
            return 0
        }
    }

    private func runSamples(since day: Date) async throws -> [RunSample] {
        let running = NSCompoundPredicate(andPredicateWithSubpredicates: [
            recorded(since: day), HKQuery.predicateForWorkouts(with: .running),
        ])
        let query = HKSampleQueryDescriptor(predicates: [.workout(running)], sortDescriptors: [SortDescriptor(\.startDate)])
        return try await query.result(for: health).map { workout in
            let meters = workout.statistics(for: distance)?.sumQuantity() ?? workout.totalDistance
            return RunSample(source: workout.sourceRevision.source.bundleIdentifier,
                             start: workout.startDate, end: workout.endDate,
                             meters: meters?.doubleValue(for: .meter()) ?? 0)
        }
    }

    /// Looks up which apps have been saving data, for the connection screen.
    func loadSources() async {
        guard isConnected else { return }
        let recent = HKQuery.predicateForSamples(withStart: .now.addingTimeInterval(-30 * 86400), end: nil)
        var names = Set<String>()
        for type in [steps, workouts] as [HKSampleType] {
            names.formUnion(await sourceNames(of: type, matching: recent))
        }
        guard isConnected else { return }
        sources = names.sorted()
    }

    private func sourceNames(of type: HKSampleType, matching predicate: NSPredicate) async -> [String] {
        await withCheckedContinuation { done in
            health.execute(HKSourceQuery(sampleType: type, samplePredicate: predicate) { _, found, _ in
                done.resume(returning: (found ?? []).map(\.name))
            })
        }
    }

    // MARK: - Updates in the background

    /// Health wakes the app when there's new data: soon after a workout is saved, about hourly for steps.
    private func startObserving() {
        guard observers.isEmpty, isAvailable else { return }
        for type in [steps, workouts] as [HKSampleType] {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { [weak self] _, finished, _ in
                Task { @MainActor in
                    await self?.sync()
                    finished()
                }
            }
            health.execute(query)
            observers.append(query)
            health.enableBackgroundDelivery(for: type, frequency: type == workouts ? .immediate : .hourly) { _, _ in }
        }
    }

    // MARK: - Simulator testing

    #if targetEnvironment(simulator)
    private var writeTypes: Set<HKSampleType> { [steps, distance, workouts] }

    /// Saves real Health samples, so the whole path can be tested without walking.
    func simulatorAdd(steps count: Int) async {
        let end = Date.now
        let sample = HKQuantitySample(type: steps, quantity: HKQuantity(unit: .count(), doubleValue: Double(count)),
                                      start: end.addingTimeInterval(-60), end: end)
        try? await health.save(sample)
        await sync()
    }

    func simulatorAddRun(miles: Double) async {
        let end = Date.now
        let start = end.addingTimeInterval(-30)
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .running
        let builder = HKWorkoutBuilder(healthStore: health, configuration: configuration, device: nil)
        let sample = HKQuantitySample(type: distance, quantity: HKQuantity(unit: .mile(), doubleValue: miles), start: start, end: end)
        try? await builder.beginCollection(at: start)
        try? await builder.addSamples([sample])
        try? await builder.endCollection(at: end)
        _ = try? await builder.finishWorkout()
        await sync()
    }
    #else
    private var writeTypes: Set<HKSampleType> { [] }
    #endif
}
