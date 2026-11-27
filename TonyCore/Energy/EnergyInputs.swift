import Foundation
import MemberwiseInit

/// One stretch of sleep, with the moments the sleeper woke up during it.
@MemberwiseInit(.public)
public struct SleepPeriod: Codable, Sendable, Hashable {
    public var interval: DateInterval
    public var awakenings: [Date] = []
}

/// Something that drains or recharges energy while awake.
@MemberwiseInit(.public)
public struct EnergyActivity: Codable, Sendable, Hashable {
    public enum Kind: Codable, Sendable, Hashable {
        case meeting
        /// Work hours outside meetings.
        case work
        /// The trip to or from the office; it costs its drain when it starts.
        case commute
        /// An active step of a task.
        case task(Effort)
        /// A step that runs on its own, like a washing machine.
        case backgroundTask
        case workout(WorkoutIntensity)
        /// A walk recharges when it ends.
        case walk
        /// A nap counts as sleep.
        case nap
    }

    public enum WorkoutIntensity: String, Codable, Sendable, Hashable, CaseIterable {
        case light
        case moderate
        case vigorous
    }

    public var kind: Kind
    public var interval: DateInterval
}

/// What the energy model reads for a stretch of time. Plain values: where they come from is the caller's business.
@MemberwiseInit(.public)
public struct EnergyInputs: Sendable, Hashable {
    public var sleep: [SleepPeriod] = []
    public var activities: [EnergyActivity] = []
}

extension Routine {
    /// The nights of the routine that touch the interval: from bedtime to the next wake time.
    public func sleepPeriods(in interval: DateInterval, calendar: Calendar) -> [SleepPeriod] {
        func time(_ components: DateComponents, on day: Date) -> Date {
            calendar.date(bySettingHour: components.hour ?? 0, minute: components.minute ?? 0, second: 0, of: day) ?? day
        }
        var periods: [SleepPeriod] = []
        var day = calendar.startOfDay(for: interval.start.addingTimeInterval(-86_400))
        while day < interval.end, let nextDay = calendar.date(byAdding: .day, value: 1, to: day) {
            // A bedtime before noon is after midnight, so it belongs to the next day.
            let start = time(bedtime, on: (bedtime.hour ?? 0) < 12 ? nextDay : day)
            let wake = time(wakeTime, on: nextDay)
            if wake > start, wake > interval.start, start < interval.end {
                periods.append(SleepPeriod(interval: DateInterval(start: start, end: wake)))
            }
            day = nextDay
        }
        return periods
    }
}
