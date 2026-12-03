#if DEBUG
import TonyAdapters
import SwiftUI
import TonyCore
import TonyPresentation
import UserNotifications

/// Debug builds only: what the system will really deliver, read from the notification center.
struct NotificationCheckView: View {
    let feed: NotificationFeed
    @State private var access: PermissionStatus?
    @State private var pending: [UNNotificationRequest] = []

    var body: some View {
        List {
            Section {
                Text(verbatim: "Access: \(access.map(\.rawValue) ?? "checking")")
                Button { Task { await fireTestNotification() } } label: { Text(verbatim: "Fire one in 5 s") }
                Button { Task { await reschedule() } } label: { Text(verbatim: "Reschedule now") }
            }
            Section(header: Text(verbatim: "Pending: \(pending.count)")) {
                ForEach(pending, id: \.identifier) { request in
                    VStack(alignment: .leading) {
                        Text(verbatim: "\(fireDate(of: request)?.formatted(date: .abbreviated, time: .shortened) ?? "no date")  \(request.content.body)")
                        Text(verbatim: request.identifier)
                            .foregroundStyle(.secondary)
                    }
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                }
            }
        }
        .navigationTitle(Text(verbatim: "Notification check"))
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        access = await UserNotificationsPermission.currentStatus
        let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
        pending = requests.sorted { (fireDate(of: $0) ?? .distantFuture) < (fireDate(of: $1) ?? .distantFuture) }
    }

    private func fireDate(of request: UNNotificationRequest) -> Date? {
        (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
            ?? (request.trigger as? UNTimeIntervalNotificationTrigger)?.nextTriggerDate()
    }

    /// Sets up the notifications of the current plan, then shows what the system holds.
    private func reschedule() async {
        await feed.reschedule()
        await load()
    }

    /// The system shows no banner while the app is open, so lock the phone within the 5 seconds.
    private func fireTestNotification() async {
        let content = UNMutableNotificationContent()
        content.body = "Debug notification"
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "debug-test", content: content, trigger: trigger))
        await load()
    }
}
#endif
