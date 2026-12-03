import HealthKit
import TonyCore

/// Health's sleep, workouts, heart rate and steps, read only. Access is asked by `HealthKitPermission`.
public struct HealthKitSource: HealthSource {
    private let store: HKHealthStore
    private let observation = Observation()

    public init(store: HKHealthStore) {
        self.store = store
    }

    public func reading(in interval: DateInterval) async throws -> HealthReading {
        guard HKHealthStore.isHealthDataAvailable(),
            try await store.statusForAuthorizationRequest(toShare: [], read: HealthKitPermission.readTypes) == .unnecessary
        else {
            return .unavailable
        }
        // Each query gets its own predicate: an NSPredicate is not Sendable.
        func touching() -> NSPredicate {
            HKQuery.predicateForSamples(withStart: interval.start, end: interval.end)
        }
        async let sleep = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: touching())], sortDescriptors: [])
            .result(for: store)
        async let workouts = HKSampleQueryDescriptor(predicates: [.workout(touching())], sortDescriptors: []).result(for: store)
        async let heartRates = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.heartRate), predicate: touching())], sortDescriptors: [])
            .result(for: store)
        async let steps = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.stepCount), predicate: touching())], sortDescriptors: [])
            .result(for: store)

        let beatsPerMinute = HKUnit.count().unitDivided(by: .minute())
        let mets = HKUnit(from: "kcal/(kg*hr)")
        return .samples(HealthSamples(
            sleep: try await sleep.compactMap { sample in
                Self.stage(of: sample.value).map { SleepSample(interval: DateInterval(start: sample.startDate, end: sample.endDate), stage: $0) }
            },
            workouts: try await workouts.map { workout in
                WorkoutSample(
                    interval: DateInterval(start: workout.startDate, end: workout.endDate),
                    averageMETs: (workout.metadata?[HKMetadataKeyAverageMETs] as? HKQuantity)?.doubleValue(for: mets)
                )
            },
            heartRates: try await heartRates.map { HeartRateSample(date: $0.startDate, beatsPerMinute: $0.quantity.doubleValue(for: beatsPerMinute)) },
            steps: try await steps.map { StepSample(interval: DateInterval(start: $0.startDate, end: $0.endDate), count: $0.quantity.doubleValue(for: .count())) }
        ))
    }

    /// Calls `onNewData` when Health gets new sleep or workouts, in the background too. iOS relaunches the app for it,
    /// so this runs at every launch. Does nothing before Health access is granted. A type that failed to register is tried
    /// again at the next call, and one already registered is left alone.
    public func observeNewData(_ onNewData: @escaping @Sendable () async -> Void) async {
        guard HKHealthStore.isHealthDataAvailable(),
            (try? await store.statusForAuthorizationRequest(toShare: [], read: HealthKitPermission.readTypes)) == .unnecessary
        else { return }
        for type in [HKCategoryType(.sleepAnalysis), HKObjectType.workoutType()] {
            await observation.register(type, in: store, onNewData: onNewData)
        }
    }

    private actor Observation {
        private var observers: [HKObjectType: HKObserverQuery] = [:]
        private var typesWithBackgroundDelivery: Set<HKObjectType> = []

        func register(_ type: HKSampleType, in store: HKHealthStore, onNewData: @escaping @Sendable () async -> Void) async {
            if observers[type] == nil {
                let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
                    guard error == nil else { return completion() }
                    // HealthKit does not mark its completion handler Sendable, but it may be called from any thread.
                    nonisolated(unsafe) let finish = completion
                    Task {
                        await onNewData()
                        finish()
                    }
                }
                store.execute(query)
                observers[type] = query
            }
            guard !typesWithBackgroundDelivery.contains(type) else { return }
            if (try? await store.enableBackgroundDelivery(for: type, frequency: .hourly)) != nil {
                typesWithBackgroundDelivery.insert(type)
            }
        }
    }

    private static func stage(of value: Int) -> SleepSample.Stage? {
        guard let analysis = HKCategoryValueSleepAnalysis(rawValue: value) else { return nil }
        if analysis == .inBed {
            return .inBed
        }
        if analysis == .awake {
            return .awake
        }
        return HKCategoryValueSleepAnalysis.allAsleepValues.contains(analysis) ? .asleep : nil
    }
}
