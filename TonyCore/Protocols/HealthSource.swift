import Foundation
import MemberwiseInit

/// The user's Health data, read only: sleep, workouts, heart rate and steps. Access is asked through the health
/// `PermissionProvider`. Health never says whether reading was refused: then every read is just empty.
public protocol HealthSource: Sendable {
    /// The samples that touch the interval. Throws when Health cannot be read, as while the iPhone is locked.
    func reading(in interval: DateInterval) async throws -> HealthReading
}

public enum HealthReading: Sendable, Hashable {
    /// Health is not on this device, or the user was not asked yet: what was kept before still holds.
    case unavailable
    case samples(HealthSamples)
}

/// Samples as Health gives them, from every source. Tony keeps none of them, only the totals it makes from them.
@MemberwiseInit(.public)
public struct HealthSamples: Sendable, Hashable {
    public var sleep: [SleepSample] = []
    public var workouts: [WorkoutSample] = []
    public var heartRates: [HeartRateSample] = []
    public var steps: [StepSample] = []
}

/// A stretch of a sleep analysis: in bed (the iPhone's sleep schedule), asleep (any stage) or awake.
@MemberwiseInit(.public)
public struct SleepSample: Sendable, Hashable {
    public enum Stage: Sendable, Hashable {
        case inBed
        case asleep
        case awake
    }

    public var interval: DateInterval
    public var stage: Stage
}

@MemberwiseInit(.public)
public struct WorkoutSample: Sendable, Hashable {
    public var interval: DateInterval
    /// The average intensity over the whole workout, in kcal/(kg·h); nil when the workout has none.
    public var averageMETs: Double? = nil
}

@MemberwiseInit(.public)
public struct HeartRateSample: Sendable, Hashable {
    public var date: Date
    public var beatsPerMinute: Double
}

@MemberwiseInit(.public)
public struct StepSample: Sendable, Hashable {
    public var interval: DateInterval
    public var count: Double
}
