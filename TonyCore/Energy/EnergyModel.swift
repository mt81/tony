import Foundation
import MemberwiseInit

/// The sleep reservoir at one moment (SAFTE, Hursh et al. 2004). One unit is one minute of effective sleep.
@MemberwiseInit(.public)
public struct EnergyState: Codable, Sendable, Hashable {
    public var reservoir: Double
    /// The most the reservoir holds now; lasting sleep debt lowers it.
    public var capacity: Double
    public var isAsleep: Bool = false
    /// Minutes since waking up; grogginess fades with them.
    public var minutesAwake: Int = 10_000
    /// How intense sleep was when it ended: deeper sleep leaves longer grogginess.
    public var wakeIntensity: Double = 0
    /// Minutes the refill still pauses after an awakening.
    public var pauseMinutes: Int = 0

    /// A full reservoir, long awake.
    public static func rested(_ configuration: EnergyConfiguration) -> EnergyState {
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

    public var endDate: Date {
        start.addingTimeInterval(Double(charges.count) * 60)
    }

    /// The charge in the minute that holds the date; nil outside the forecast.
    public func charge(at date: Date) -> Double? {
        let index = Int((date.timeIntervalSince(start) / 60).rounded(.down))
        return charges.indices.contains(index) ? charges[index] : nil
    }

    /// The lowest charge while awake inside the interval; nil when no awake minute is in it.
    public func lowestCharge(in interval: DateInterval) -> Double? {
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
        simulate(from: state, at: start, until: end, inputs: inputs, calendar: calendar, configuration: configuration, recordsCauses: false).forecast
    }

    /// Where the charge went over `interval`, from the charge at its start to the charge at its end. The forecast must
    /// run a minute past the interval's end, since the charge at a minute is read before that minute's drain.
    public static func ledger(
        over interval: DateInterval,
        from state: EnergyState,
        at start: Date,
        until end: Date,
        inputs: EnergyInputs,
        calendar: Calendar,
        configuration: EnergyConfiguration
    ) -> EnergyLedger {
        let simulation = simulate(from: state, at: start, until: end, inputs: inputs, calendar: calendar, configuration: configuration, recordsCauses: true)
        let count = simulation.components.count
        func minute(_ date: Date) -> Int {
            min(max(Int((date.timeIntervalSince(start) / 60).rounded()), 0), count - 1)
        }
        guard count > 0 else { return EnergyLedger(start: 0, end: 0, entries: []) }
        let first = minute(interval.start)
        let last = minute(interval.end)
        var amounts: [EnergyLedger.Cause: Double] = [:]
        let unit = configuration.safte.capacityMinutes / 100
        for index in first..<max(last, first) {
            let percentPerUnit = 100 * unit / simulation.components[index].capacity
            if !simulation.forecast.asleep[index] {
                amounts[.awake, default: 0] -= 100 * configuration.safte.awakeDrainMinutesPerMinute / simulation.components[index].capacity
            }
            for source in simulation.sources[index] {
                let drain = simulation.forecast.asleep[index] ? 0 : source.drain
                amounts[source.cause, default: 0] -= (drain + source.lump) * percentPerUnit
            }
        }
        amounts[.timeOfDay] = simulation.components[last].swing - simulation.components[first].swing
        amounts[.grogginess] = simulation.components[first].grogginess - simulation.components[last].grogginess
        return EnergyLedger(
            start: simulation.components[first].charge,
            end: simulation.components[last].charge,
            entries: amounts.filter { $0.value != 0 }.map { EnergyLedger.Entry(cause: $0.key, percent: $0.value) }
        )
    }

    private struct Simulation {
        var forecast: EnergyForecast
        /// The pieces of the charge at the start of each minute; empty unless the causes are recorded.
        var components: [ChargeComponents] = []
        /// What each minute drains and recharges, by cause; empty unless the causes are recorded.
        var sources: [[Load.Source]] = []
    }

    private static func simulate(
        from state: EnergyState,
        at start: Date,
        until end: Date,
        inputs: EnergyInputs,
        calendar: Calendar,
        configuration: EnergyConfiguration,
        recordsCauses: Bool
    ) -> Simulation {
        let minutes = max(Int((end.timeIntervalSince(start) / 60).rounded()), 0)
        let load = Load(minutes: minutes, start: start, inputs: inputs, configuration: configuration, recordsCauses: recordsCauses)
        var recorded: [ChargeComponents] = []
        let safte = configuration.safte
        let unit = safte.capacityMinutes / 100

        var state = state
        var charges: [Double] = []
        charges.reserveCapacity(minutes)
        var offset = 0
        for minute in 0..<minutes {
            let date = start.addingTimeInterval(Double(minute) * 60)
            if minute % 60 == 0 {
                offset = calendar.timeZone.secondsFromGMT(for: date)
            }
            let hour = ((date.timeIntervalSince1970 + Double(offset)) / 3600).truncatingRemainder(dividingBy: 24)
            let rhythm = rhythm(atHour: hour, safte)
            // Waking up starts the grogginess in that very minute.
            if !load.asleep[minute] && state.isAsleep {
                state.isAsleep = false
                state.minutesAwake = 0
            }
            let pieces = components(state, rhythm: rhythm, safte)
            charges.append(pieces.charge)
            if recordsCauses {
                recorded.append(pieces)
            }

            if load.asleep[minute] {
                state.isAsleep = true
                state.minutesAwake = 0
                if load.awakenings[minute] {
                    state.pauseMinutes = safte.awakeningPauseMinutes
                }
                let debt = safte.feedbackPerMinute * (state.capacity - state.reservoir)
                if state.pauseMinutes > 0 {
                    state.pauseMinutes -= 1
                } else {
                    let intensity = min(max(debt - safte.sleepPropensityMinutesPerMinute * rhythm, 0), safte.maximumSleepMinutesPerMinute)
                    state.reservoir += intensity
                    state.wakeIntensity = intensity
                }
                // Eq. 10 of Hursh et al. 2004: both terms apply at every minute of sleep. The first lowers the capacity
                // while the debt is above the threshold and raises it below; the second restores it slowly. Never above full.
                state.capacity += safte.capacityLossMinutesPerMinute * (1 - debt / safte.capacityLossThreshold)
                    + safte.capacityRecoveryPerMinute * (safte.capacityMinutes - state.capacity)
                state.capacity = min(state.capacity, safte.capacityMinutes)
            } else {
                if state.isAsleep {
                    state.isAsleep = false
                    state.minutesAwake = 0
                }
                state.reservoir -= safte.awakeDrainMinutesPerMinute + load.drain[minute] * unit
                state.minutesAwake += 1
            }
            state.reservoir -= load.lumps[minute] * unit
            state.reservoir = min(max(state.reservoir, 0), state.capacity)
        }
        return Simulation(
            forecast: EnergyForecast(start: start, charges: charges, asleep: load.asleep, end: state),
            components: recorded,
            sources: load.sources
        )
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

/// Where the charge went between two moments, in % of a full charge; negative entries are drains.
public struct EnergyLedger: Sendable, Hashable {
    public enum Cause: Sendable, Hashable {
        /// Being awake.
        case awake
        /// The grogginess after waking fading.
        case grogginess
        /// The time of day rhythm.
        case timeOfDay
        /// The recharge of a short gap between meetings or steps.
        case breakRecharge
        /// What the activity drains or recharges, including its start cost.
        case activity(EnergyActivity)
    }

    public struct Entry: Sendable, Hashable {
        public var cause: Cause
        public var percent: Double
    }

    public var start: Double
    public var end: Double
    /// The causes that changed the charge; `start` plus their sum is `end`.
    public var entries: [Entry]
}

/// The inputs laid out minute by minute: asleep or not, the drain each minute and the one-off costs and recharges, in %.
private struct Load {
    var asleep: [Bool]
    var awakenings: [Bool]
    /// % of a full reservoir each minute.
    var drain: [Double]
    /// % of a full reservoir at that minute; negative recharges.
    var lumps: [Double]
    /// The same drains and lumps by cause, kept only when asked.
    var sources: [[Source]] = []

    struct Source {
        var cause: EnergyLedger.Cause
        var drain: Double = 0
        var lump: Double = 0
    }

    init(minutes: Int, start: Date, inputs: EnergyInputs, configuration: EnergyConfiguration, recordsCauses: Bool) {
        asleep = Array(repeating: false, count: minutes)
        awakenings = Array(repeating: false, count: minutes)
        drain = Array(repeating: 0, count: minutes)
        lumps = Array(repeating: 0, count: minutes)
        if recordsCauses {
            sources = Array(repeating: [], count: minutes)
        }

        func index(_ date: Date) -> Int {
            min(max(Int((date.timeIntervalSince(start) / 60).rounded()), 0), minutes)
        }
        func range(_ interval: DateInterval) -> Range<Int> {
            index(interval.start)..<max(index(interval.end), index(interval.start))
        }
        func addDrain(_ value: Double, at minute: Int, for cause: EnergyLedger.Cause) {
            drain[minute] += value
            if recordsCauses {
                sources[minute].append(Source(cause: cause, drain: value))
            }
        }
        func addLump(_ value: Double, at date: Date, for cause: EnergyLedger.Cause) {
            let minute = min(index(date), minutes - 1)
            if minute >= 0 {
                lumps[minute] += value
                if recordsCauses {
                    sources[minute].append(Source(cause: cause, lump: value))
                }
            }
        }

        for period in inputs.sleep {
            for minute in range(period.interval) {
                asleep[minute] = true
            }
            for awakening in period.awakenings where period.interval.contains(awakening) {
                let minute = index(awakening)
                if minute < minutes {
                    awakenings[minute] = true
                }
            }
        }

        let activities = inputs.activities.sorted { $0.interval.start < $1.interval.start }
        let breakMinimum = configuration.breakMinimumMinutes * 60

        // Meetings drain more the longer they run back to back.
        var meetingMinutes = Array(repeating: false, count: minutes)
        var runStart: Date?
        var runEnd = Date.distantPast
        for meeting in activities where meeting.kind == .meeting {
            let cause = EnergyLedger.Cause.activity(meeting)
            if runStart == nil || meeting.interval.start.timeIntervalSince(runEnd) >= breakMinimum {
                runStart = meeting.interval.start
            }
            runEnd = max(runEnd, meeting.interval.end)
            let first = index(runStart ?? meeting.interval.start)
            for minute in range(meeting.interval) where !meetingMinutes[minute] {
                meetingMinutes[minute] = true
                let hours = Double((minute - first) / 60)
                addDrain(configuration.meetingPercentPerHour * pow(configuration.meetingGrowthPerHour, hours) / 60, at: minute, for: cause)
            }
        }

        // Work hours drain outside meetings; lunch splits the work into runs.
        let mentalRuns = Self.runs(of: activities.filter(\.isActiveTask).map(\.interval), breakMinimum: breakMinimum)
        for activity in activities {
            let cause = EnergyLedger.Cause.activity(activity)
            switch activity.kind {
            case .work:
                let first = index(activity.interval.start)
                for minute in range(activity.interval) where !meetingMinutes[minute] {
                    let hours = Double((minute - first) / 60)
                    addDrain(configuration.workPercentPerHour * pow(configuration.workGrowthPerHour, hours) / 60, at: minute, for: cause)
                }
            case .commute:
                addLump(configuration.commutePercent, at: activity.interval.start, for: cause)
            case .task(let effort):
                let rate = configuration.physicalPercentPerHour.rate(effort.physical) * configuration.feelingMultiplier.factor(effort.feeling)
                let mental = configuration.mentalPercentPerHour.rate(effort.mental)
                let runStart = mentalRuns.last { $0 <= activity.interval.start } ?? activity.interval.start
                let first = index(runStart)
                for minute in range(activity.interval) {
                    addDrain(rate / 60, at: minute, for: cause)
                    if Double(minute - first) >= configuration.mentalAfterMinutes {
                        addDrain(mental / 60, at: minute, for: cause)
                    }
                }
                addLump(configuration.taskStartPercent, at: activity.interval.start, for: cause)
            case .workout(.vigorous):
                for minute in range(activity.interval) {
                    addDrain(configuration.vigorousWorkoutPercentPerHour / 60, at: minute, for: cause)
                }
            case .workout(.light), .workout(.moderate):
                addLump(-configuration.lightWorkoutRechargePercent, at: activity.interval.end, for: cause)
            case .walk:
                addLump(-configuration.walkRechargePercent, at: activity.interval.end, for: cause)
            case .nap:
                for minute in range(activity.interval) {
                    asleep[minute] = true
                }
            case .meeting:
                break
            }
        }

        // A short gap between two meetings or steps is a break.
        var lastEnd: Date?
        for activity in activities where activity.kind == .meeting || activity.isActiveTask {
            if let lastEnd {
                let gap = activity.interval.start.timeIntervalSince(lastEnd)
                if gap >= breakMinimum && gap <= configuration.breakMaximumMinutes * 60 {
                    addLump(-configuration.breakRechargePercent, at: activity.interval.start, for: .breakRecharge)
                }
            }
            lastEnd = max(lastEnd ?? activity.interval.end, activity.interval.end)
        }
    }

    /// The starts of the runs the intervals form when gaps shorter than a break join them.
    private static func runs(of intervals: [DateInterval], breakMinimum: TimeInterval) -> [Date] {
        var starts: [Date] = []
        var end = Date.distantPast
        for interval in intervals.sorted(by: { $0.start < $1.start }) {
            if starts.isEmpty || interval.start.timeIntervalSince(end) >= breakMinimum {
                starts.append(interval.start)
            }
            end = max(end, interval.end)
        }
        return starts
    }
}

extension EnergyActivity {
    fileprivate var isActiveTask: Bool {
        if case .task = kind { true } else { false }
    }
}
