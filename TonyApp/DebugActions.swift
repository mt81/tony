import SwiftUI
import TonyAdapters
import TonyCore
import TonyDebug
import TonyLog
import TonyPresentation
import UserNotifications

extension AppStores {
    /// The developer screens, on the app's stores and log.
    var debugRoot: DebugRoot {
        DebugRoot(
            logs: DebugRoot.Logs(recording: logging.recording, plan: .plan, notifications: .notifications, refresh: .refresh, model: .model),
            modelCheck: AnyView(StoreView(now: now, dataModel: modelCheck.dataModel, content: ModelCheckScreen.init)),
            calendarCheck: AnyView(StoreView(now: now, dataModel: calendarDebug.dataModel, content: CalendarDebugScreen.init)),
            actions: DebugRoot.Actions(
                fireNotification: { await Self.fireTestNotification() },
                rescheduleNotifications: { await notifications.reschedule() },
                // Today shows the new plan through the plans it follows.
                replanToday: { await coordinator.replanToday() }
            )
        )
    }

    /// The system shows no banner while the app is open, so lock the phone within the 5 seconds.
    private static func fireTestNotification() async {
        let content = UNMutableNotificationContent()
        content.body = "Debug notification"
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "debug-test", content: content, trigger: trigger))
    }
}
