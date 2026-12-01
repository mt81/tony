import HealthKit
import TonyCore

/// Read access to sleep, workouts, heart rate and steps. Health never says whether reading was refused,
/// so once its prompt has been answered, access counts as granted.
actor HealthKitPermission: PermissionProvider {
    nonisolated let permission = Permission.health
    private let store: HKHealthStore

    init(store: HKHealthStore) {
        self.store = store
    }

    private static var readTypes: Set<HKObjectType> {
        [HKCategoryType(.sleepAnalysis), HKObjectType.workoutType(), HKQuantityType(.heartRate), HKQuantityType(.stepCount)]
    }

    func status() async -> PermissionStatus {
        guard HKHealthStore.isHealthDataAvailable() else { return .denied }
        let request = try? await store.statusForAuthorizationRequest(toShare: [], read: Self.readTypes)
        return request == .unnecessary ? .granted : .notDetermined
    }

    func request() async -> PermissionStatus {
        guard await status() == .notDetermined else { return await status() }
        try? await store.requestAuthorization(toShare: [], read: Self.readTypes)
        return await status()
    }
}
