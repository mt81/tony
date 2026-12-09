import Foundation
import MemberwiseInit

/// The sleep reservoir at one moment (SAFTE, Hursh et al. 2004). One unit is one minute of effective sleep.
@MemberwiseInit
public struct EnergyState: Codable, Sendable, Hashable {
    var reservoir: Double
    /// The most the reservoir holds now; lasting sleep debt lowers it.
    public var capacity: Double
    var isAsleep: Bool = false
    /// Minutes since waking up; grogginess fades with them.
    var minutesAwake: Int = 10_000
    /// How intense sleep was when it ended: deeper sleep leaves longer grogginess.
    var wakeIntensity: Double = 0
    /// Minutes the refill still pauses after an awakening.
    var pauseMinutes: Int = 0

    /// Whether the two differ by less than a day's charge can tell: below 0.02% of a full reservoir, a day that starts from
    /// either gives the same plan, so the days after a change need not be worked out again (Matteo, 8 Dec).
    func isClose(to other: EnergyState) -> Bool {
        let tolerance = 0.0002
        func near(_ first: Double, _ second: Double) -> Bool {
            abs(first - second) <= tolerance * max(abs(first), abs(second), 1)
        }
        return near(reservoir, other.reservoir) && near(capacity, other.capacity) && near(wakeIntensity, other.wakeIntensity)
            && isAsleep == other.isAsleep && minutesAwake == other.minutesAwake && pauseMinutes == other.pauseMinutes
    }

    /// A full reservoir, long awake.
    static func rested(_ configuration: EnergyConfiguration) -> EnergyState {
        EnergyState(reservoir: configuration.safte.capacityMinutes, capacity: configuration.safte.capacityMinutes)
    }
}

/// The charge minute by minute over a stretch of time, and the state at its end.
public struct EnergyForecast: Sendable, Hashable {
    public var start: Date
    /// The charge at the start of each minute, in % of the same person well rested.
    public var charges: [Double]
    public var asleep: [Bool]
    public var end: EnergyState
    /// How each step of the model went, so a change to the inputs can be worked out from the difference.
    var steps: [Step] = []

    /// One step of the model, before its load is taken.
    struct Step: Sendable, Hashable {
        let charge: Double
        let reservoir: Double
        let capacity: Double
        /// How much the charge moves per unit the reservoir moves, at this step's rhythm.
        let chargePerUnit: Double
        /// What the inputs take from the reservoir this step, in units; negative recharges.
        let load: Double
        /// The reservoir hit empty or full this step.
        let clamped: Bool
    }

    public var endDate: Date {
        start.addingTimeInterval(Double(charges.count) * 60)
    }

    /// The charge in the minute that holds the date; nil outside the forecast.
    public func charge(at date: Date) -> Double? {
        let index = Int((date.timeIntervalSince(start) / 60).rounded(.down))
        return charges.indices.contains(index) ? charges[index] : nil
    }

    /// The lowest charge while awake inside the interval; nil when no awake minute is in it.
    func lowestCharge(in interval: DateInterval) -> Double? {
        let first = max(Int((interval.start.timeIntervalSince(start) / 60).rounded()), 0)
        let last = min(Int((interval.end.timeIntervalSince(start) / 60).rounded()), charges.count)
        guard first < last else { return nil }
        return (first..<last).filter { !asleep[$0] }.map { charges[$0] }.min()
    }
}

/// Tony's battery: SAFTE's reservoir, with Tony's drains and recharges on it. Pure and deterministic.
public enum EnergyModel {
    /// The charge from `start` to `end`, starting from `state`.
    public static func forecast(
        from state: EnergyState,
        at start: Date,
        until end: Date,
        inputs: EnergyInputs,
        calendar: Calendar,
        configuration: EnergyConfiguration
    ) -> EnergyForecast {
        let minutes = max(Int((end.timeIntervalSince(start) / 60).rounded()), 0)
        let step = Double(stepMinutes)
        let steps = (minutes + stepMinutes - 1) / stepMinutes
        let load = EnergyLoad(steps: steps, of: stepMinutes, start: start, inputs: inputs, configuration: configuration)
        let safte = configuration.safte
        let unit = safte.capacityMinutes / 100

        var state = state
        var charges: [Double] = []
        charges.reserveCapacity(steps)
        var records: [EnergyForecast.Step] = []
        records.reserveCapacity(steps)
        var offset = 0
        for index in 0..<steps {
            let date = start.addingTimeInterval(Double(index * stepMinutes) * 60)
            if (index * stepMinutes) % 60 == 0 {
                offset = calendar.timeZone.secondsFromGMT(for: date)
            }
            let hour = ((date.timeIntervalSince1970 + Double(offset)) / 3600).truncatingRemainder(dividingBy: 24)
            let rhythm = rhythm(atHour: hour, safte)
            // Waking up starts the grogginess in that very step.
            if !load.asleep[index] && state.isAsleep {
                state.isAsleep = false
                state.minutesAwake = 0
            }
            charges.append(components(state, rhythm: rhythm, safte).charge)
            let before = state

            if load.asleep[index] {
                state.isAsleep = true
                state.minutesAwake = 0
                if load.awakenings[index] {
                    state.pauseMinutes = safte.awakeningPauseMinutes
                }
                let debt = safte.feedbackPerMinute * (state.capacity - state.reservoir)
                if state.pauseMinutes > 0 {
                    state.pauseMinutes = max(state.pauseMinutes - stepMinutes, 0)
                } else {
                    let intensity = min(max(debt - safte.sleepPropensityMinutesPerMinute * rhythm, 0), safte.maximumSleepMinutesPerMinute)
                    state.reservoir += intensity * step
                    state.wakeIntensity = intensity
                }
                // Eq. 10 of Hursh et al. 2004: both terms apply at every minute of sleep. The first lowers the capacity
                // while the debt is above the threshold and raises it below; the second restores it slowly. Never above full.
                state.capacity += (safte.capacityLossMinutesPerMinute * (1 - debt / safte.capacityLossThreshold)
                    + safte.capacityRecoveryPerMinute * (safte.capacityMinutes - state.capacity)) * step
                state.capacity = min(state.capacity, safte.capacityMinutes)
            } else {
                if state.isAsleep {
                    state.isAsleep = false
                    state.minutesAwake = 0
                }
                state.reservoir -= safte.awakeDrainMinutesPerMinute * step + load.drain[index] * unit
                state.minutesAwake += stepMinutes
            }
            state.reservoir -= load.lumps[index] * unit
            let unclamped = state.reservoir
            state.reservoir = min(max(state.reservoir, 0), state.capacity)
            records.append(EnergyForecast.Step(
                charge: charges[index],
                reservoir: before.reservoir,
                capacity: before.capacity,
                chargePerUnit: (100 - rhythm * safte.circadianDebtAmplitudePercent) / before.capacity,
                load: load.units(at: index, unit: unit),
                clamped: unclamped != state.reservoir
            ))
        }
        return EnergyForecast(
            start: start,
            charges: everyMinute(charges, count: minutes),
            asleep: (0..<minutes).map { load.asleep[$0 / stepMinutes] },
            end: state,
            steps: records
        )
    }

    /// The model steps this many minutes at a time: a minute at a time costs five times as much and changes little, as the
    /// reservoir moves slowly.
    static let stepMinutes = 5

    /// The charges of each step spread over its minutes, in a straight line to the next step's.
    static func everyMinute(_ charges: [Double], count: Int) -> [Double] {
        (0..<count).map { minute in
            let index = minute / stepMinutes
            guard index + 1 < charges.count else { return charges[index] }
            let share = Double(minute % stepMinutes) / Double(stepMinutes)
            return charges[index] + (charges[index + 1] - charges[index]) * share
        }
    }

    /// How long a step takes at this charge: its duration at 100% and above, up to 1 + the maximum slowdown times it at 0%.
    public static func duration(of base: TimeInterval, atCharge charge: Double, _ configuration: EnergyConfiguration) -> TimeInterval {
        let charge = min(max(charge, 0), 100)
        let scale = configuration.slowdownScalePercent
        // Shifted so that the slowdown is exactly 0 at 100%.
        let share = (exp(-charge / scale) - exp(-100 / scale)) / (1 - exp(-100 / scale))
        return base * (1 + configuration.maximumSlowdownMultiple * share)
    }

    /// The time of day rhythm, c(t): highest around 20:00, a dip around 14:00, lowest around 4:00.
    static func rhythm(atHour hour: Double, _ safte: EnergyConfiguration.Safte) -> Double {
        let peak = safte.circadianPeakHour
        return cos(2 * .pi * (hour - peak) / 24)
            + safte.secondPeakRatio * cos(4 * .pi * (hour - peak - safte.secondPeakOffsetHours) / 24)
    }

    /// The effectiveness: the reservoir's share, the rhythm's swing, minus grogginess.
    static func components(_ state: EnergyState, rhythm: Double, _ safte: EnergyConfiguration.Safte) -> ChargeComponents {
        let debtShare = (state.capacity - state.reservoir) / state.capacity
        let swing = rhythm * (safte.circadianAmplitudePercent + safte.circadianDebtAmplitudePercent * debtShare)
        var grogginess = 0.0
        if !state.isAsleep, state.minutesAwake < safte.inertiaMinutes, state.wakeIntensity > 0 {
            grogginess = safte.inertiaMaximumPercent * exp(-safte.inertiaRatePerMinute * Double(state.minutesAwake) / state.wakeIntensity)
        }
        return ChargeComponents(share: 100 * state.reservoir / state.capacity, swing: swing, grogginess: grogginess, capacity: state.capacity)
    }

    static func charge(_ state: EnergyState, rhythm: Double, _ safte: EnergyConfiguration.Safte) -> Double {
        components(state, rhythm: rhythm, safte).charge
    }
}

struct ChargeComponents {
    var share: Double
    var swing: Double
    var grogginess: Double
    var capacity: Double

    var charge: Double { share + swing - grogginess }
}
