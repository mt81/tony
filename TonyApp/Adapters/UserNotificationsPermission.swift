import TonyCore
import UserNotifications

/// Alerts and sounds for Tony's notifications; no badge.
actor UserNotificationsPermission: PermissionProvider {
    nonisolated let permission = Permission.notifications

    static var currentStatus: PermissionStatus {
        get async {
            switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
            case .authorized, .provisional, .ephemeral: .granted
            case .notDetermined: .notDetermined
            default: .denied
            }
        }
    }

    func status() async -> PermissionStatus {
        await Self.currentStatus
    }

    func request() async -> PermissionStatus {
        guard await Self.currentStatus == .notDetermined else { return await Self.currentStatus }
        let isGranted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        return isGranted ? .granted : .denied
    }
}
