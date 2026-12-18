import Foundation

/// One night's sleep as Tony keeps it: its main stretch and totals, never Health's samples.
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

    public init(
        day: Date,
        interval: DateInterval,
        minutesAsleep: Int,
        awakenings: Int,
        source: Source,
        averageHeartRate: Double? = nil
    ) {
        self.day = day
        self.interval = interval
        self.minutesAsleep = minutesAsleep
        self.awakenings = awakenings
        self.source = source
        self.averageHeartRate = averageHeartRate
    }
}

/// One day's workouts as Tony keeps them: when each one was and how intense.
public struct WorkoutDay: Codable, Sendable, Hashable {
    /// The start of the day.
    public var day: Date
    public var workouts: [Workout]

    public init(day: Date, workouts: [Workout]) {
        self.day = day
        self.workouts = workouts
    }
}

public struct Workout: Codable, Sendable, Hashable {
    public var interval: DateInterval
    public var intensity: EnergyActivity.WorkoutIntensity

    public init(interval: DateInterval, intensity: EnergyActivity.WorkoutIntensity) {
        self.interval = interval
        self.intensity = intensity
    }
}

extension Night {
    /// The night that ends on the day of `day`: the longest stretch of asleep samples, those less than the sleep gap apart joined;
    /// without asleep samples, the same from the time in bed. Nil when Health has neither.
    static func ending(on day: Date, from samples: HealthSamples, calendar: Calendar, configuration: EnergyConfiguration) -> Night? {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }
        let gap = configuration.sleepGapMinutes * 60
        for (stage, source) in [(SleepSample.Stage.asleep, Source.sleepTracker), (.inBed, .sleepSchedule)] {
            // Several sources can record the same sleep: their overlaps count once.
            let pieces = samples.sleep.filter { $0.stage == stage }.map(\.interval).merged(within: 0)
            guard let main = pieces.merged(within: gap)
                .filter({ $0.end >= start && $0.end < end })
                .max(by: { $0.duration < $1.duration })
            else {
                continue
            }
            let asleep = pieces.filter { main.contains($0.start) }.reduce(0) { $0 + $1.duration }
            let awakenings = samples.sleep.filter { $0.stage == .awake }.map(\.interval).merged(within: 0)
                .filter { $0.start >= main.start && $0.end <= main.end }
            let moving = samples.steps.filter { $0.count > 0 }.map(\.interval)
            let heartRates = samples.heartRates
                .filter { sample in main.contains(sample.date) && !moving.contains { $0.contains(sample.date) } }
                .map(\.beatsPerMinute)
            return Night(
                day: start,
                interval: main,
                minutesAsleep: Int((asleep / 60).rounded()),
                awakenings: awakenings.count,
                source: source,
                averageHeartRate: heartRates.isEmpty ? nil : heartRates.reduce(0, +) / Double(heartRates.count)
            )
        }
        return nil
    }

    /// The night for the energy model, its awakenings spread evenly over it.
    var sleepPeriod: SleepPeriod {
        let step = interval.duration / Double(awakenings + 1)
        return SleepPeriod(interval: interval, awakenings: (0..<awakenings).map { interval.start.addingTimeInterval(step * Double($0 + 1)) })
    }
}

extension WorkoutDay {
    /// The workouts that start on the day of `day`, each with its intensity.
    public static func on(_ day: Date, from samples: HealthSamples, calendar: Calendar, configuration: EnergyConfiguration) -> WorkoutDay {
        let start = calendar.startOfDay(for: day)
        return WorkoutDay(
            day: start,
            workouts: samples.workouts
                .filter { calendar.isDate($0.interval.start, inSameDayAs: start) }
                .sorted { $0.interval.start < $1.interval.start }
                .map { Workout(interval: $0.interval, intensity: configuration.intensity(averageMETs: $0.averageMETs)) }
        )
    }
}

extension EnergyConfiguration {
    /// A workout's intensity from its average METs; moderate when it has none.
    public func intensity(averageMETs: Double?) -> EnergyActivity.WorkoutIntensity {
        guard let averageMETs else { return .moderate }
        if averageMETs >= vigorousWorkoutMETs {
            return .vigorous
        }
        return averageMETs >= moderateWorkoutMETs ? .moderate : .light
    }
}

extension [DateInterval] {
    /// The intervals in start order, those that overlap or are less than `gap` apart joined into one.
    fileprivate func merged(within gap: TimeInterval) -> [DateInterval] {
        var merged: [DateInterval] = []
        for interval in sorted(by: { $0.start < $1.start }) {
            if let last = merged.last, interval.start.timeIntervalSince(last.end) < gap || interval.start <= last.end {
                merged[merged.count - 1] = DateInterval(start: last.start, end: Swift.max(last.end, interval.end))
            } else {
                merged.append(interval)
            }
        }
        return merged
    }
}
