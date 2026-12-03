import EventKit
import TonyCore

/// Full access to the user's calendars, which Tony needs to read when they are busy.
public actor EventKitCalendarPermission: PermissionProvider {
    nonisolated public let permission = Permission.calendar
    private let store = EKEventStore()

    public init() {}

    public static var currentStatus: PermissionStatus {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }
    }

    public func status() -> PermissionStatus {
        Self.currentStatus
    }

    public func request() async -> PermissionStatus {
        guard Self.currentStatus == .notDetermined else { return Self.currentStatus }
        let isGranted = (try? await store.requestFullAccessToEvents()) ?? false
        return isGranted ? .granted : .denied
    }
}
