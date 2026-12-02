/// The numbers of the energy model, read from `PlannerConfiguration.yaml`. Percentages are of a full reservoir.
public struct EnergyConfiguration: Codable, Sendable, Hashable {
    /// SAFTE, with the defaults of Hursh et al. 2004. Times are in minutes and hours of the day.
    public struct Safte: Codable, Sendable, Hashable {
        /// A full reservoir, in minutes of effective sleep.
        public var capacityMinutes: Double
        /// What being awake drains each minute.
        public var awakeDrainMinutesPerMinute: Double
        /// How much faster sleep refills a lower reservoir (f).
        public var feedbackPerMinute: Double
        /// How much the time of day speeds sleep up or slows it down (a_s).
        public var sleepPropensityMinutesPerMinute: Double
        public var maximumSleepMinutesPerMinute: Double
        /// The refill pauses this long after each awakening.
        public var awakeningPauseMinutes: Int
        /// The capacity drops while the sleep debt term is above the threshold (k1, k2), and returns otherwise (k3).
        public var capacityLossMinutesPerMinute: Double
        public var capacityLossThreshold: Double
        public var capacityRecoveryPerMinute: Double
        /// The time of day rhythm: its peak (p), the second peak's offset (p') and size (β).
        public var circadianPeakHour: Double
        public var secondPeakOffsetHours: Double
        public var secondPeakRatio: Double
        /// The rhythm's swing on the charge, in %, and how much more it swings with debt (a1, a2).
        public var circadianAmplitudePercent: Double
        public var circadianDebtAmplitudePercent: Double
        /// Grogginess after waking, in %, its decay, and how long it lasts.
        public var inertiaMaximumPercent: Double
        public var inertiaRatePerMinute: Double
        public var inertiaMinutes: Int
    }

    public struct PhysicalRates: Codable, Sendable, Hashable {
        public var none: Double
        public var light: Double
        public var moderate: Double
        public var hard: Double

        func rate(_ physical: Effort.Physical) -> Double {
            switch physical {
            case .none: none
            case .light: light
            case .moderate: moderate
            case .hard: hard
            }
        }
    }

    public struct MentalRates: Codable, Sendable, Hashable {
        public var none: Double
        public var light: Double
        public var focused: Double
        public var demanding: Double

        func rate(_ mental: Effort.Mental) -> Double {
            switch mental {
            case .none: none
            case .light: light
            case .focused: focused
            case .demanding: demanding
            }
        }
    }

    public struct FeelingFactors: Codable, Sendable, Hashable {
        public var neutral: Double
        public var tedious: Double
        public var stressful: Double
        public var enjoyable: Double

        func factor(_ feeling: Effort.Feeling) -> Double {
            switch feeling {
            case .neutral: neutral
            case .tedious: tedious
            case .stressful: stressful
            case .enjoyable: enjoyable
            }
        }
    }

    public var safte: Safte
    /// The lowest the charge may go during the day; under it, a rest is proposed.
    public var minimumChargePercent: Double
    /// The charge still needed at bedtime.
    public var minimumBedtimeChargePercent: Double
    /// Meetings drain this much each hour, times the growth for each further hour of a back-to-back run.
    public var meetingPercentPerHour: Double
    public var meetingGrowthPerHour: Double
    public var workPercentPerHour: Double
    public var workGrowthPerHour: Double
    /// Each way, on office days.
    public var commutePercent: Double
    /// A task's rate each hour by physical effort, times its feeling.
    public var physicalPercentPerHour: PhysicalRates
    /// Mental effort drains each hour only after this long without a break.
    public var mentalPercentPerHour: MentalRates
    public var mentalAfterMinutes: Double
    public var feelingMultiplier: FeelingFactors
    /// Each separate start of a step.
    public var taskStartPercent: Double
    public var vigorousWorkoutPercentPerHour: Double
    /// A light or moderate workout adds this when it ends.
    public var lightWorkoutRechargePercent: Double
    /// A gap of this length between two meetings or steps is a break: it recharges and ends the run.
    public var breakRechargePercent: Double
    public var breakMinimumMinutes: Double
    public var breakMaximumMinutes: Double
    public var walkRechargePercent: Double
    /// A step takes up to 1 + this times longer as the charge nears 0%, growing exponentially; barely at all at 50%.
    public var maximumSlowdownMultiple: Double
    /// The charge, in %, over which the slowdown shrinks by e: smaller keeps it near 0% longer.
    public var slowdownScalePercent: Double
    /// The nap the rest question proposes.
    public var restMinutes: Double
    /// Days of the routine simulated before the first day, from a full reservoir.
    public var warmUpDays: Int
    /// Asleep samples less than this apart make one stretch of sleep.
    public var sleepGapMinutes: Double
    /// A workout's average METs from which it is moderate, and from which it is vigorous; under the first, light.
    public var moderateWorkoutMETs: Double
    public var vigorousWorkoutMETs: Double
}
