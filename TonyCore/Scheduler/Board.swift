import Foundation

/// The undone sets while the scheduler works on them, and the charge each day starts with, kept up to date as they change.
struct Board {
    let input: SchedulerInput
    let history: TaskHistory
    private(set) var sets: TaskSets
    /// Each day's charge with its tasks, and the day's energy it comes from; nil while it depends on a day that changed.
    private var forecasts: [EnergyForecast?]
    private var energies: [DayEnergy?]
    private let subtaskDurations: [UUID: TimeInterval]
    /// The tasks on each day read, by day index, so a day is looked at without going through every task.
    private var byDay: [[SchedulerTask]]
    /// The time of each day read that no task takes, in order.
    private var free: [[DateInterval]]

    init(_ input: SchedulerInput, heads: [SchedulerTask]) {
        self.input = input
        history = TaskHistory(log: input.log, scheduled: input.list)
        sets = TaskSets(heads: heads)
        forecasts = Array(repeating: nil, count: input.days.count)
        energies = Array(repeating: nil, count: input.days.count)
        byDay = Array(repeating: [], count: input.days.count)
        free = input.days.map { [$0.interval] }
        subtaskDurations = Dictionary(input.tasks.flatMap(\.steps).map { ($0.id, $0.duration) }) { first, _ in first }
        for task in sets.tasks {
            for index in dayIndexes(overlapping: task.interval) {
                byDay[index].append(task)
            }
        }
        refreshFree(on: input.days.indices)
    }

    var list: [SchedulerTask] {
        sets.heads
    }

    /// What the task's subtask lasts before the charge stretches it; its own duration when the subtask is gone.
    func baseDuration(of task: SchedulerTask) -> TimeInterval {
        subtaskDurations[task.subtaskID] ?? task.duration
    }

    /// The earliest the set may go on, after the waits that follow what it already did.
    func waitAfterDone(_ setID: UUID) -> Date? {
        Scheduler.waitAfterDone(setID, in: input.log)
    }

    /// The index of the day that holds the date; nil before today and past the last day.
    func dayIndex(of date: Date) -> Int? {
        input.days.firstIndex { $0.interval.holds(date) }
    }

    /// The tasks on the day.
    func tasks(on index: Int) -> [SchedulerTask] {
        byDay[index]
    }

    /// The time of the day that no task but the excluded ones takes, in order.
    func free(on index: Int, excluding excluded: Set<UUID>) -> [DateInterval] {
        guard byDay[index].contains(where: { excluded.contains($0.id) }) else { return free[index] }
        return input.days[index].interval.subtracting(byDay[index].filter { !excluded.contains($0.id) }.map(\.interval))
    }

    private mutating func refreshFree(on indexes: some Sequence<Int>) {
        for index in indexes {
            free[index] = input.days[index].interval.subtracting(byDay[index].map(\.interval))
        }
    }

    /// The set stored, and the charge of the days it touches worked out again.
    mutating func store(_ set: [SchedulerTask]) {
        guard let setID = set.first?.setID else { return }
        let touched = take(setID) + set.flatMap { dayIndexes(overlapping: $0.interval) }
        sets.store(set)
        for task in set {
            for index in dayIndexes(overlapping: task.interval) {
                byDay[index].append(task)
            }
        }
        refreshFree(on: Set(touched))
        invalidate(Set(touched))
    }

    mutating func remove(setID: UUID) {
        let touched = take(setID)
        sets.remove(setID: setID)
        refreshFree(on: Set(touched))
        invalidate(Set(touched))
    }

    /// The set's tasks taken off their days; the days they were on.
    private mutating func take(_ setID: UUID) -> [Int] {
        let ids = Set(sets[setID].map(\.id))
        let touched = sets[setID].flatMap { dayIndexes(overlapping: $0.interval) }
        for index in Set(touched) {
            byDay[index].removeAll { ids.contains($0.id) }
        }
        return touched
    }

    /// The indexes of the days read that the interval overlaps.
    private func dayIndexes(overlapping interval: DateInterval) -> [Int] {
        guard let first = input.days.firstIndex(where: { $0.interval.end > interval.start }) else { return [] }
        return Array(input.days[first...].prefix { $0.interval.start < interval.end }.indices)
    }

    /// The charge of the touched days worked out again, and carried to the days after them while it changes the charge
    /// they start with.
    private mutating func invalidate(_ touched: Set<Int>) {
        guard let first = touched.min() else { return }
        for index in touched {
            forecasts[index] = nil
        }
        let lastTouched = touched.max() ?? first
        var index = first
        while index + 1 < forecasts.count, let builtFrom = energies[index + 1]?.start {
            if !forecast(on: index).end.isClose(to: builtFrom) {
                energies[index + 1] = nil
                forecasts[index + 1] = nil
            } else if index >= lastTouched {
                break
            }
            index += 1
        }
    }

    /// The day's charge, from what the days before it leave.
    mutating func energy(on index: Int) -> DayEnergy {
        if let cached = energies[index] {
            return cached
        }
        let made = DayEnergy(day: input.days[index], start: index == 0 ? input.energy.morning : forecast(on: index - 1).end, input: input)
        energies[index] = made
        return made
    }

    /// The day's charge with its tasks but the excluded ones; kept until the day changes.
    mutating func forecast(on index: Int, excluding excluded: Set<UUID> = []) -> EnergyForecast {
        guard !byDay[index].contains(where: { excluded.contains($0.id) }) else {
            return energy(on: index).forecast(adding: activities(on: index, excluding: excluded))
        }
        if let cached = forecasts[index] {
            return cached
        }
        let made = energy(on: index).forecast(adding: activities(on: index))
        forecasts[index] = made
        return made
    }

    /// What the tasks planned on the day drain; a task already over is not counted.
    func activities(on index: Int, excluding excluded: Set<UUID> = []) -> [EnergyActivity] {
        byDay[index]
            .filter { !excluded.contains($0.id) && $0.interval.end > input.now }
            .map(Scheduler.activity(of:))
    }
}
