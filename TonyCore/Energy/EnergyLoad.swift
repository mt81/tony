import Foundation

/// The inputs laid out step by step: asleep or not, the drain each step and the one-off costs and recharges, in %.
struct EnergyLoad {
    var asleep: [Bool]
    var awakenings: [Bool]
    /// % of a full reservoir each step.
    var drain: [Double]
    /// % of a full reservoir at that step; negative recharges.
    var lumps: [Double]
    private let steps: Int
    private let stepMinutes: Int
    private let start: Date
    private let configuration: EnergyConfiguration

    init(steps: Int, of stepMinutes: Int, start: Date, inputs: EnergyInputs, configuration: EnergyConfiguration) {
        asleep = Array(repeating: false, count: steps)
        awakenings = Array(repeating: false, count: steps)
        drain = Array(repeating: 0, count: steps)
        lumps = Array(repeating: 0, count: steps)
        self.steps = steps
        self.stepMinutes = stepMinutes
        self.start = start
        self.configuration = configuration

        addSleep(inputs.sleep)
        let activities = inputs.activities.sorted { $0.interval.start < $1.interval.start }
        let meetingSteps = addMeetingDrain(activities)
        addActivityLoads(activities, meetingSteps: meetingSteps)
        addBreakRecharges(activities)
    }

    /// What the activities take from the reservoir in the step, in units; negative recharges.
    func units(at step: Int, unit: Double) -> Double {
        (asleep[step] ? 0 : drain[step] * unit) + lumps[step] * unit
    }

    private func index(_ date: Date) -> Int {
        min(max(Int((date.timeIntervalSince(start) / Double(60 * stepMinutes)).rounded()), 0), steps)
    }

    /// The hours from the step `first` to the step `step`, whole hours only.
    private func wholeHours(from first: Int, to step: Int) -> Double {
        Double((step - first) * stepMinutes / 60)
    }

    private func range(_ interval: DateInterval) -> Range<Int> {
        index(interval.start)..<max(index(interval.end), index(interval.start))
    }

    private mutating func addLump(_ value: Double, at date: Date) {
        let step = min(index(date), steps - 1)
        if step >= 0 {
            lumps[step] += value
        }
    }

    private mutating func addSleep(_ periods: [SleepPeriod]) {
        for period in periods {
            for step in range(period.interval) {
                asleep[step] = true
            }
            for awakening in period.awakenings where period.interval.contains(awakening) {
                let step = index(awakening)
                if step < steps {
                    awakenings[step] = true
                }
            }
        }
    }

    /// A rate per hour as the share of it one step takes.
    private func perStep(_ perHour: Double) -> Double {
        perHour * Double(stepMinutes) / 60
    }

    /// Meetings drain more the longer they run back to back. Returns the steps in a meeting.
    private mutating func addMeetingDrain(_ activities: [EnergyActivity]) -> [Bool] {
        let breakMinimum = configuration.breakMinimumMinutes * 60
        var meetingSteps = Array(repeating: false, count: steps)
        var runStart: Date?
        var runEnd = Date.distantPast
        for meeting in activities where meeting.kind == .meeting {
            if runStart == nil || meeting.interval.start.timeIntervalSince(runEnd) >= breakMinimum {
                runStart = meeting.interval.start
            }
            runEnd = max(runEnd, meeting.interval.end)
            let first = index(runStart ?? meeting.interval.start)
            for step in range(meeting.interval) where !meetingSteps[step] {
                meetingSteps[step] = true
                let hours = wholeHours(from: first, to: step)
                drain[step] += perStep(configuration.meetingPercentPerHour * pow(configuration.meetingGrowthPerHour, hours))
            }
        }
        return meetingSteps
    }

    private mutating func addActivityLoads(_ activities: [EnergyActivity], meetingSteps: [Bool]) {
        // Lunch splits the tasks into runs.
        let mentalRuns = Self.runs(of: activities.filter(\.isActiveTask).map(\.interval), breakMinimum: configuration.breakMinimumMinutes * 60)
        for activity in activities {
            switch activity.kind {
            case .work:
                addWorkDrain(activity.interval, meetingSteps: meetingSteps)
            case .commute:
                addLump(configuration.commutePercent, at: activity.interval.start)
            case .task(let effort):
                addTaskLoad(activity.interval, effort: effort, mentalRuns: mentalRuns)
            case .workout(.vigorous):
                addDrain(perStep(configuration.vigorousWorkoutPercentPerHour), over: activity.interval)
            case .workout(.light), .workout(.moderate):
                addLump(-configuration.lightWorkoutRechargePercent, at: activity.interval.end)
            case .walk:
                addLump(-configuration.walkRechargePercent, at: activity.interval.end)
            case .nap:
                for step in range(activity.interval) {
                    asleep[step] = true
                }
            case .meeting:
                break
            }
        }
    }

    private mutating func addDrain(_ value: Double, over interval: DateInterval) {
        for step in range(interval) {
            drain[step] += value
        }
    }

    /// Work hours drain outside meetings.
    private mutating func addWorkDrain(_ interval: DateInterval, meetingSteps: [Bool]) {
        let first = index(interval.start)
        for step in range(interval) where !meetingSteps[step] {
            let hours = wholeHours(from: first, to: step)
            drain[step] += perStep(configuration.workPercentPerHour * pow(configuration.workGrowthPerHour, hours))
        }
    }

    private mutating func addTaskLoad(_ interval: DateInterval, effort: Effort, mentalRuns: [Date]) {
        let rate = configuration.physicalPercentPerHour.rate(effort.physical) * configuration.feelingMultiplier.factor(effort.feeling)
        let mental = configuration.mentalPercentPerHour.rate(effort.mental)
        let runStart = mentalRuns.last { $0 <= interval.start } ?? interval.start
        let first = index(runStart)
        for step in range(interval) {
            drain[step] += perStep(rate)
            if Double((step - first) * stepMinutes) >= configuration.mentalAfterMinutes {
                drain[step] += perStep(mental)
            }
        }
        addLump(configuration.taskStartPercent, at: interval.start)
    }

    /// A short gap between two meetings or steps is a break.
    private mutating func addBreakRecharges(_ activities: [EnergyActivity]) {
        let breakMinimum = configuration.breakMinimumMinutes * 60
        var lastEnd: Date?
        for activity in activities where activity.kind == .meeting || activity.isActiveTask {
            if let lastEnd {
                let gap = activity.interval.start.timeIntervalSince(lastEnd)
                if gap >= breakMinimum && gap <= configuration.breakMaximumMinutes * 60 {
                    addLump(-configuration.breakRechargePercent, at: activity.interval.start)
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
    var isActiveTask: Bool {
        if case .task = kind { true } else { false }
    }
}
