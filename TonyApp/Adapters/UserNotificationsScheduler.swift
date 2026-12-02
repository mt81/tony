import Foundation
import TonyCore
import TonyPresentation
import UserNotifications

struct UserNotificationsScheduler: NotificationScheduler {
    static let taskCategory = "task"
    static let stepIDKey = "stepID"

    /// Without `.foreground`, the actions run with the app in the background.
    static func registerTaskActions() {
        let actions = NotificationAction.allCases.map { action in
            UNNotificationAction(
                identifier: action.rawValue,
                title: action.title(locale: .current),
                options: action == .notToday ? [.destructive] : []
            )
        }
        let category = UNNotificationCategory(identifier: taskCategory, actions: actions, intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    func replace(with notifications: [LocalNotification]) async {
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
