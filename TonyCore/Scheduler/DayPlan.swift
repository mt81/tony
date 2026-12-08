import Foundation
import MemberwiseInit

/// What the scheduler suggests for a day, in time order.
@MemberwiseInit
public struct DayPlan: Codable, Sendable, Hashable {
    /// Why an item sits where it does. Tony puts this into words; the timeline shows it under the title.
    public enum Reason: String, Codable, Sendable, Hashable, CaseIterable {
        case beforeBlock
        case afterBlock
        case needsEvening
        case earliestFit
    }

    @MemberwiseInit(.public)
    public struct Item: Codable, Sendable, Hashable, Identifiable {
        public var schedulerTaskID: UUID
        public var taskID: UUID
        public var stepID: UUID
        /// As long as the step takes at the charge it starts with.
        public var interval: DateInterval
        public var reason: Reason
        /// The forecast charge when the step starts, in %.
        public var charge: Double? = nil

        public var id: UUID { schedulerTaskID }
    }

    public var items: [Item]
}

/// Days with the tasks the scheduler gave them.
@MemberwiseInit
public struct WeekPlan: Codable, Sendable, Hashable {
    @MemberwiseInit(.public)
    public struct Day: Codable, Sendable, Hashable {
        /// The start of the day.
        public var date: Date
        public var plan: DayPlan
    }

    /// In date order.
    public var days: [Day]
}

/// What the user can answer to a suggested item.
public enum PlanAction: String, Codable, Sendable, Hashable, CaseIterable {
    case done
    case later
    case notToday
}
