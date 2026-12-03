import Foundation
import UserNotifications

/// The system shows no notification while its app is open unless the app says so.
public final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    private let onButton: @Sendable (_ identifier: String, _ stepID: UUID) async -> Void

    public init(onButton: @escaping @Sendable (_ identifier: String, _ stepID: UUID) async -> Void) {
        self.onButton = onButton
    }

    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    /// Tapping the notification only opens the app; the buttons of a task notification answer it.
    // The completion handler goes back on the main thread: UIKit stops the app when the system finishes a tap anywhere else.
    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        let identifier = response.actionIdentifier
        let stepID = (response.notification.request.content.userInfo[UserNotificationsScheduler.stepIDKey] as? String).flatMap(UUID.init)
        let onButton = onButton
        Task {
            if let stepID {
                await onButton(identifier, stepID)
            }
            await MainActor.run { completionHandler() }
        }
    }
}
