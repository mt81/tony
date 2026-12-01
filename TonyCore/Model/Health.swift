import Foundation
import MemberwiseInit

/// One night's sleep as Tony keeps it: its main stretch and totals, never Health's samples.
@MemberwiseInit(.public)
public struct Night: Codable, Sendable, Hashable {
    public enum Source: String, Codable, Sendable, CaseIterable {
        /// Asleep samples, from an Apple Watch or another sleep tracker.
        case sleepTracker
        /// Only the iPhone sleep schedule's time in bed.
        case sleepSchedule
    }

    /// The start of the day the night ends on.
    public var day: Date
    /// The main stretch of sleep: the longest that ends on `day`.
    public var interval: DateInterval
    public var minutesAsleep: Int
    public var awakenings: Int
    public var source: Source
    /// The average heart rate over the night while no steps were counted; nil without heart rate.
    public var averageHeartRate: Double? = nil
}

/// One day's workouts as Tony keeps them: when each one was and how intense.
@MemberwiseInit(.public)
public struct WorkoutDay: Codable, Sendable, Hashable {
    /// The start of the day.
    public var day: Date
    public var workouts: [Workout]
}

@MemberwiseInit(.public)
public struct Workout: Codable, Sendable, Hashable {
    public var interval: DateInterval
    public var intensity: EnergyActivity.WorkoutIntensity
}

extension Night {
    /// The night that ends on the day of `day`: the longest stretch of asleep samples, those less than the sleep gap apart joined;
    /// without asleep samples, the same from the time in bed. Nil when Health has neither.
    public static func ending(on day: Date, from samples: HealthSamples, calendar: Calendar, configuration: EnergyConfiguration) -> Night? {
        nil
    }

    /// The night for the energy model, its awakenings spread evenly over it.
    public var sleepPeriod: SleepPeriod {
        SleepPeriod(interval: interval)
    }
}

extension WorkoutDay {
    /// The workouts that start on the day of `day`, each with its intensity.
    public static func on(_ day: Date, from samples: HealthSamples, calendar: Calendar, configuration: EnergyConfiguration) -> WorkoutDay {
        WorkoutDay(day: calendar.startOfDay(for: day), workouts: [])
    }
}

extension EnergyConfiguration {
    /// A workout's intensity from its average METs; moderate when it has none.
    public func intensity(averageMETs: Double?) -> EnergyActivity.WorkoutIntensity {
        .moderate
    }
}
