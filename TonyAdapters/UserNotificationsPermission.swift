import TonyCore
import UserNotifications

/// Alerts and sounds for Tony's notifications; no badge.
public actor UserNotificationsPermission: PermissionProvider {
    public nonisolated let permission = Permission.notifications

    public init() {}

    public static var currentStatus: PermissionStatus {
        get async {
            switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
            case .authorized, .provisional, .ephemeral: .granted
            case .notDetermined: .notDetermined
            default: .denied
            }
        }
    }

    public func status() async -> PermissionStatus {
        await Self.currentStatus
    }

    public func request() async -> PermissionStatus {
        guard await Self.currentStatus == .notDetermined else { return await Self.currentStatus }
        let isGranted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        return isGranted ? .granted : .denied
    }
}
