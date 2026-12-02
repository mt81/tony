import Foundation
import MemberwiseInit

/// A notification ready for the system: when, and what it says.
@MemberwiseInit(.public)
public struct LocalNotification: Sendable, Hashable, Identifiable {
    public var id: String
    public var date: Date
    public var body: String
    /// The step the notification is about; nil for the morning summary.
    public var step: DayPlan.Item? = nil
}

public protocol NotificationScheduler: Sendable {
    /// Makes `notifications` the only ones pending.
    func replace(with notifications: [LocalNotification]) async
}
