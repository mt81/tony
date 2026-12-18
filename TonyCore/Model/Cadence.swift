import Foundation

/// How a repeating task comes due again: one interval after it was last done, or after it was created when never done.
public struct Cadence: Codable, Sendable, Hashable {
    public var interval: Interval

    public init(interval: Interval) {
        self.interval = interval
    }

    public struct Interval: Codable, Sendable, Hashable {
        public enum Unit: String, Codable, Sendable, Hashable, CaseIterable {
            case day
            case week
            case month
            case year
        }

        public var count: Int
        public var unit: Unit

        public init(count: Int, unit: Unit) {
            self.count = count
            self.unit = unit
        }
    }

    public static func every(_ count: Int, _ unit: Interval.Unit) -> Cadence {
        Cadence(interval: Interval(count: count, unit: unit))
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

/// When a task happens.
public enum Schedule: Codable, Sendable, Hashable {
    /// Once, at any time from `start` and by `end`; nil leaves that side open.
    case onceBetween(start: Date?, end: Date?)
    /// Once, at exactly this time: placed there even on a meeting or over the budget, and never moved by the scheduler.
    case onceAt(exactlyAt: Date)
    case repeating(Cadence)
}

extension Cadence {
    /// A count its unit offers.
    var isSensible: Bool {
        (1...interval.unit.maximumCount).contains(interval.count)
    }
}
