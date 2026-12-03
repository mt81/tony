import HealthKit
import TonyCore

/// Read access to sleep, workouts, heart rate and steps. Health never says whether reading was refused,
/// so once its prompt has been answered, access counts as granted.
public actor HealthKitPermission: PermissionProvider {
    nonisolated public let permission = Permission.health
    private let store: HKHealthStore

    public init(store: HKHealthStore) {
        self.store = store
    }

    static var readTypes: Set<HKObjectType> {
        [HKCategoryType(.sleepAnalysis), HKObjectType.workoutType(), HKQuantityType(.heartRate), HKQuantityType(.stepCount)]
    }

    public func status() async -> PermissionStatus {
        guard HKHealthStore.isHealthDataAvailable() else { return .denied }
        let request = try? await store.statusForAuthorizationRequest(toShare: [], read: Self.readTypes)
        return request == .unnecessary ? .granted : .notDetermined
    }

    public func request() async -> PermissionStatus {
        guard await status() == .notDetermined else { return await status() }
        try? await store.requestAuthorization(toShare: [], read: Self.readTypes)
        return await status()
    }
}
