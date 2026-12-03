import Foundation

/// The inputs laid out minute by minute: asleep or not, the drain each minute and the one-off costs and recharges, in %.
struct EnergyLoad {
    var asleep: [Bool]
    var awakenings: [Bool]
    /// % of a full reservoir each minute.
    var drain: [Double]
    /// % of a full reservoir at that minute; negative recharges.
    var lumps: [Double]
    private let minutes: Int
    private let start: Date
    private let configuration: EnergyConfiguration

    init(minutes: Int, start: Date, inputs: EnergyInputs, configuration: EnergyConfiguration) {
        asleep = Array(repeating: false, count: minutes)
        awakenings = Array(repeating: false, count: minutes)
        drain = Array(repeating: 0, count: minutes)
        lumps = Array(repeating: 0, count: minutes)
        self.minutes = minutes
        self.start = start
        self.configuration = configuration

        addSleep(inputs.sleep)
        let activities = inputs.activities.sorted { $0.interval.start < $1.interval.start }
        let meetingMinutes = addMeetingDrain(activities)
        addActivityLoads(activities, meetingMinutes: meetingMinutes)
        addBreakRecharges(activities)
    }

    private func index(_ date: Date) -> Int {
        min(max(Int((date.timeIntervalSince(start) / 60).rounded()), 0), minutes)
    }

    private func range(_ interval: DateInterval) -> Range<Int> {
        index(interval.start)..<max(index(interval.end), index(interval.start))
    }

    private mutating func addLump(_ value: Double, at date: Date) {
        let minute = min(index(date), minutes - 1)
        if minute >= 0 {
            lumps[minute] += value
        }
    }

    private mutating func addSleep(_ periods: [SleepPeriod]) {
        for period in periods {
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
    }

    /// Meetings drain more the longer they run back to back. Returns the minutes in a meeting.
    private mutating func addMeetingDrain(_ activities: [EnergyActivity]) -> [Bool] {
        let breakMinimum = configuration.breakMinimumMinutes * 60
        var meetingMinutes = Array(repeating: false, count: minutes)
        var runStart: Date?
        var runEnd = Date.distantPast
        for meeting in activities where meeting.kind == .meeting {
            if runStart == nil || meeting.interval.start.timeIntervalSince(runEnd) >= breakMinimum {
                runStart = meeting.interval.start
            }
            runEnd = max(runEnd, meeting.interval.end)
            let first = index(runStart ?? meeting.interval.start)
            for minute in range(meeting.interval) where !meetingMinutes[minute] {
                meetingMinutes[minute] = true
                let hours = Double((minute - first) / 60)
                drain[minute] += configuration.meetingPercentPerHour * pow(configuration.meetingGrowthPerHour, hours) / 60
            }
        }
        return meetingMinutes
    }

    private mutating func addActivityLoads(_ activities: [EnergyActivity], meetingMinutes: [Bool]) {
        // Lunch splits the tasks into runs.
        let mentalRuns = Self.runs(of: activities.filter(\.isActiveTask).map(\.interval), breakMinimum: configuration.breakMinimumMinutes * 60)
        for activity in activities {
            switch activity.kind {
            case .work:
                addWorkDrain(activity.interval, meetingMinutes: meetingMinutes)
            case .commute:
                addLump(configuration.commutePercent, at: activity.interval.start)
            case .task(let effort):
                addTaskLoad(activity.interval, effort: effort, mentalRuns: mentalRuns)
            case .workout(.vigorous):
                addDrain(configuration.vigorousWorkoutPercentPerHour / 60, over: activity.interval)
            case .workout(.light), .workout(.moderate):
                addLump(-configuration.lightWorkoutRechargePercent, at: activity.interval.end)
            case .walk:
                addLump(-configuration.walkRechargePercent, at: activity.interval.end)
            case .nap:
                for minute in range(activity.interval) {
                    asleep[minute] = true
                }
            case .meeting:
                break
            }
        }
    }

    private mutating func addDrain(_ value: Double, over interval: DateInterval) {
        for minute in range(interval) {
            drain[minute] += value
        }
    }

    /// Work hours drain outside meetings.
    private mutating func addWorkDrain(_ interval: DateInterval, meetingMinutes: [Bool]) {
        let first = index(interval.start)
        for minute in range(interval) where !meetingMinutes[minute] {
            let hours = Double((minute - first) / 60)
            drain[minute] += configuration.workPercentPerHour * pow(configuration.workGrowthPerHour, hours) / 60
        }
    }

    private mutating func addTaskLoad(_ interval: DateInterval, effort: Effort, mentalRuns: [Date]) {
        let rate = configuration.physicalPercentPerHour.rate(effort.physical) * configuration.feelingMultiplier.factor(effort.feeling)
        let mental = configuration.mentalPercentPerHour.rate(effort.mental)
        let runStart = mentalRuns.last { $0 <= interval.start } ?? interval.start
        let first = index(runStart)
        for minute in range(interval) {
            drain[minute] += rate / 60
            if Double(minute - first) >= configuration.mentalAfterMinutes {
                drain[minute] += mental / 60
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
