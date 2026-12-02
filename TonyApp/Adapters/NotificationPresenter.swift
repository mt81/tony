import Foundation
import TonyPresentation
import UserNotifications

/// The system shows no notification while its app is open unless the app says so.
final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    private let responder: NotificationResponder

    init(responder: NotificationResponder) {
        self.responder = responder
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    /// Tapping the notification only opens the app; the actions of a task notification answer it.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard
            let action = NotificationAction(rawValue: response.actionIdentifier),
            let stepID = (response.notification.request.content.userInfo[UserNotificationsScheduler.stepIDKey] as? String).flatMap(UUID.init)
        else { return }
        await responder.respond(to: action, stepID: stepID)
    }
}
