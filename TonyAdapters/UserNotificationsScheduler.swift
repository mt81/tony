import Foundation
import TonyCore
import UserNotifications

public struct UserNotificationsScheduler: NotificationScheduler {
    static let taskCategory = "task"
    static let stepIDKey = "stepID"

    private let buttons: [NotificationButton]

    public init(buttons: [NotificationButton]) {
        self.buttons = buttons
    }

    /// Without `.foreground`, the buttons run with the app in the background.
    public func registerTaskButtons() {
        let actions = buttons.map { button in
            UNNotificationAction(identifier: button.identifier, title: button.title, options: button.isDestructive ? [.destructive] : [])
        }
        let category = UNNotificationCategory(identifier: Self.taskCategory, actions: actions, intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    public func replace(with notifications: [LocalNotification]) async {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        guard await UserNotificationsPermission.currentStatus == .granted else { return }
        for notification in notifications {
            let content = UNMutableNotificationContent()
            content.body = notification.body
            content.sound = .default
            if let step = notification.step {
                content.categoryIdentifier = Self.taskCategory
                content.userInfo[Self.stepIDKey] = step.stepID.uuidString
            }
            let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: notification.date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: notification.id, content: content, trigger: trigger))
        }
    }
}
