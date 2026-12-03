import Foundation
import UserNotifications

/// The system shows no notification while its app is open unless the app says so.
public final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    private let onButton: @Sendable (_ identifier: String, _ stepID: UUID) async -> Void

    public init(onButton: @escaping @Sendable (_ identifier: String, _ stepID: UUID) async -> Void) {
        self.onButton = onButton
    }

    public func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    /// Tapping the notification only opens the app; the buttons of a task notification answer it.
    public func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let stepID = (response.notification.request.content.userInfo[UserNotificationsScheduler.stepIDKey] as? String).flatMap(UUID.init) else { return }
        await onButton(response.actionIdentifier, stepID)
    }
}
