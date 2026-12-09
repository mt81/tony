import Foundation

/// The undone sets while the scheduler works on them, and the charge each day starts with, kept up to date as they change.
struct Board {
    let input: SchedulerInput
    let history: TaskHistory
    private(set) var sets: TaskSets
    /// The charge at the end of each day, nil while it depends on a day that changed.
    private var dayEnds: [EnergyState?]
    private let subtaskDurations: [UUID: TimeInterval]
    /// The tasks on each day read, by day index, so a day is looked at without going through every task.
    private var byDay: [[SchedulerTask]]

    init(_ input: SchedulerInput, heads: [SchedulerTask]) {
        self.input = input
        history = TaskHistory(log: input.log, scheduled: input.list)
        sets = TaskSets(heads: heads)
        dayEnds = Array(repeating: nil, count: input.days.count)
        byDay = Array(repeating: [], count: input.days.count)
        subtaskDurations = Dictionary(input.tasks.flatMap(\.steps).map { ($0.id, $0.duration) }) { first, _ in first }
        for task in sets.tasks {
            for index in dayIndexes(overlapping: task.interval) {
                byDay[index].append(task)
            }
        }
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
        invalidate(from: touched.min())
    }

    mutating func remove(setID: UUID) {
        let touched = take(setID)
        sets.remove(setID: setID)
        invalidate(from: touched.min())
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

    private mutating func invalidate(from index: Int?) {
        guard let index else { return }
        for later in index..<dayEnds.count {
            dayEnds[later] = nil
        }
    }

    /// The day's charge, from what the days before it leave.
    mutating func energy(on index: Int) -> DayEnergy {
        DayEnergy(day: input.days[index], start: index == 0 ? input.energy.morning : end(ofDay: index - 1), input: input)
    }

    private mutating func end(ofDay index: Int) -> EnergyState {
        if let cached = dayEnds[index] {
            return cached
        }
        let day = energy(on: index)
        let end = day.forecast(adding: activities(on: index)).end
        dayEnds[index] = end
        return end
    }

    /// What the tasks planned on the day drain; a task already over is not counted.
    func activities(on index: Int, excluding excluded: Set<UUID> = []) -> [EnergyActivity] {
        byDay[index]
            .filter { !excluded.contains($0.id) && $0.interval.end > input.now }
            .map(Scheduler.activity(of:))
    }
}
