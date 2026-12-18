import Foundation

/// A notification ready for the system: when, and what it says.
public struct LocalNotification: Sendable, Hashable, Identifiable {
    public var id: String
    public var date: Date
    public var body: String
    /// The step the notification is about; nil for the morning summary.
    public var step: DayPlan.Item? = nil

    public init(id: String, date: Date, body: String, step: DayPlan.Item? = nil) {
        self.id = id
        self.date = date
        self.body = body
        self.step = step
    }
}

public protocol NotificationScheduler: Sendable {
    /// Makes `notifications` the only ones pending.
    func replace(with notifications: [LocalNotification]) async
}
