import Foundation
import MemberwiseInit

/// How a repeating task comes due again.
@MemberwiseInit(.public)
public struct Cadence: Codable, Sendable, Hashable {
    public var interval: Interval
    public var countedFrom: Anchor

    @MemberwiseInit(.public)
    public struct Interval: Codable, Sendable, Hashable {
        public enum Unit: String, Codable, Sendable, Hashable, CaseIterable {
            case day
            case week
            case month
            case year
        }

        public var count: Int
        public var unit: Unit
    }

    public enum Anchor: Codable, Sendable, Hashable {
        /// The next time comes one interval after the last time it was done.
        case lastCompletion
        /// The task comes due on this day and every interval after it, whenever it was last done.
        case schedule(from: Date)
    }

    /// Every so many units, counted from the last time it was done.
    public static func every(_ count: Int, _ unit: Interval.Unit) -> Cadence {
        Cadence(interval: Interval(count: count, unit: unit), countedFrom: .lastCompletion)
    }
}

extension Cadence.Interval.Unit {
    var component: Calendar.Component {
        switch self {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
    }

    /// The length of one unit in days, for neglect.
    var approximateDays: Double {
        switch self {
        case .day: 1
        case .week: 7
        case .month: 30
        case .year: 365
        }
    }

    /// The largest count the task form offers.
    public var maximumCount: Int {
        switch self {
        case .day: 365
        case .week: 52
        case .month: 24
        case .year: 10
        }
    }
}

/// A target number of sessions in each period, on the days the task allows.
@MemberwiseInit(.public)
public struct Goal: Codable, Sendable, Hashable {
    public enum Period: String, Codable, Sendable, Hashable, CaseIterable {
        case day
        case week
    }

    public var target: Int
    public var period: Period
}

/// How a task comes due. One value, so a goal cannot hold a deadline or a repeating task a deadline.
public enum Schedule: Codable, Sendable, Hashable {
    /// Due once, by the deadline when it has one.
    case once(deadline: Date?)
    case repeating(Cadence)
    case goal(Goal)
    /// A nap Tony proposed and the user added: done, it counts as sleep.
    case rest
}

extension Goal.Period {
    var component: Calendar.Component {
        switch self {
        case .day: .day
        case .week: .weekOfYear
        }
    }
}

extension Cadence {
    /// A count its unit offers.
    var isSensible: Bool {
        (1...interval.unit.maximumCount).contains(interval.count)
    }
}

extension Goal {
    /// Once a day, or 1 to 7 times a week.
    var isSensible: Bool {
        switch period {
        case .day: target == 1
        case .week: (1...7).contains(target)
        }
    }

    /// The most a goal asks for in a period: once a day, or a session on each allowed day in a week.
    public static func maximumTarget(for period: Period, allowedDayCount: Int) -> Int {
        period == .day ? 1 : allowedDayCount
    }

    /// The target kept from 1 to the most the period allows.
    public func settingTarget(_ target: Int, allowedDayCount: Int) -> Goal {
        Goal(target: min(max(target, 1), Self.maximumTarget(for: period, allowedDayCount: allowedDayCount)), period: period)
    }

    /// The target is at most the days the goal allows; none means any day.
    public func lowered(toFit weekdays: Set<Locale.Weekday>) -> Goal {
        weekdays.isEmpty ? self : Goal(target: min(target, weekdays.count), period: period)
    }
}
