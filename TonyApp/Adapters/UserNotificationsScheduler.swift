import Foundation
import TonyCore
import UserNotifications

struct UserNotificationsScheduler: NotificationScheduler {
    func replace(with notifications: [LocalNotification]) async {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        guard await UserNotificationsPermission.currentStatus == .granted else { return }
        for notification in notifications {
            let content = UNMutableNotificationContent()
            content.body = notification.body
            content.sound = .default
            let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: notification.date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: notification.id, content: content, trigger: trigger))
        }
    }
}
