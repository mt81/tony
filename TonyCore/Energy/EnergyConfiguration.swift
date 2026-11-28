/// The numbers of the energy model, read from `PlannerConfiguration.json`. Percentages are of a full reservoir.
public struct EnergyConfiguration: Codable, Sendable, Hashable {
    /// SAFTE, with the defaults of Hursh et al. 2004. Times are in minutes and hours of the day.
    public struct Safte: Codable, Sendable, Hashable {
        /// A full reservoir, in minutes of effective sleep.
        public var capacity: Double
        /// What being awake drains each minute.
        public var awakeDrainPerMinute: Double
        /// How much faster sleep refills a lower reservoir (f).
        public var feedback: Double
        /// How much the time of day speeds sleep up or slows it down (a_s).
        public var sleepPropensityAmplitude: Double
        public var maximumSleepIntensity: Double
        /// The refill pauses this long after each awakening.
        public var awakeningPauseMinutes: Int
        /// The capacity drops while the sleep debt term is above the threshold (k1, k2), and returns otherwise (k3).
        public var capacityLossRate: Double
        public var capacityLossThreshold: Double
        public var capacityRecoveryRate: Double
        /// The time of day rhythm: its peak (p), the second peak's offset (p') and size (β).
        public var circadianPeakHour: Double
        public var secondPeakOffsetHours: Double
        public var secondPeakRatio: Double
        /// The rhythm's swing on the charge, in %, and how much more it swings with debt (a1, a2).
        public var circadianAmplitude: Double
        public var circadianDebtAmplitude: Double
        /// Grogginess after waking, in %, its decay, and how long it lasts.
        public var inertiaMaximum: Double
        public var inertiaRate: Double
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
    /// The lowest charge planned before a rest is proposed, in %.
    public var floor: Double
    /// The charge kept for the end of the day, in %.
    public var eveningReserve: Double
    /// Meetings drain this much each hour, times the growth for each further hour of a back-to-back run.
    public var meetingPerHour: Double
    public var meetingRunGrowth: Double
    public var workPerHour: Double
    public var workRunGrowth: Double
    /// Each way, on office days.
    public var commute: Double
    /// A task's rate each hour by physical effort, times its feeling.
    public var physicalPerHour: PhysicalRates
    /// Mental effort drains each hour only after this long without a break.
    public var mentalPerHour: MentalRates
    public var mentalAfterMinutes: Double
    public var feeling: FeelingFactors
    /// Each separate start of a step.
    public var taskStart: Double
    public var vigorousWorkoutPerHour: Double
    /// A light or moderate workout adds this when it ends.
    public var lightWorkoutRecharge: Double
    /// A gap of this length between two meetings or steps is a break: it recharges and ends the run.
    public var breakRecharge: Double
    public var breakMinimumMinutes: Double
    public var breakMaximumMinutes: Double
    public var walkRecharge: Double
    /// A step takes up to 1 + this times longer as the charge nears 0%, growing exponentially; barely at all at 50%.
    public var maximumSlowdown: Double
    /// The charge, in %, over which the slowdown shrinks by e: smaller keeps it near 0% longer.
    public var slowdownScale: Double
    /// The nap the rest question proposes.
    public var restMinutes: Double
    /// Days of the routine simulated before the first day, from a full reservoir.
    public var warmUpDays: Int
}
