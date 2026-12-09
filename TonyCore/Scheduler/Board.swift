import Foundation

/// The undone sets while the scheduler works on them, and the charge each day starts with, kept up to date as they change.
struct Board {
    let input: SchedulerInput
    let history: TaskHistory
    private(set) var sets: TaskSets
    /// The charge at the end of each day, nil while it depends on a day that changed.
    private var dayEnds: [EnergyState?]
    private let subtaskDurations: [UUID: TimeInterval]
    /// The tasks that fit no day read while more days could hold them.
    private(set) var needsMoreDaysFor: [String] = []

    init(_ input: SchedulerInput, heads: [SchedulerTask]) {
        self.input = input
        history = TaskHistory(log: input.log, scheduled: input.list)
        sets = TaskSets(heads: heads)
        dayEnds = Array(repeating: nil, count: input.days.count)
        subtaskDurations = Dictionary(input.tasks.flatMap(\.steps).map { ($0.id, $0.duration) }) { first, _ in first }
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

    mutating func askForMoreDays(for name: String) {
        needsMoreDaysFor.append(name)
    }

    /// The set stored, and the charge of the days it touches worked out again.
    mutating func store(_ set: [SchedulerTask]) {
        let touched = (sets[set.first?.setID ?? UUID()] + set).compactMap { dayIndex(of: $0.scheduledAt) }
        sets.store(set)
        invalidate(from: touched.min())
    }

    mutating func remove(setID: UUID) {
        let touched = sets[setID].compactMap { dayIndex(of: $0.scheduledAt) }
        sets.remove(setID: setID)
        invalidate(from: touched.min())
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
        let day = input.days[index].interval
        return sets.tasks
            .filter { !excluded.contains($0.id) && $0.interval.overlaps(day) && $0.interval.end > input.now }
            .map(Scheduler.activity(of:))
    }
}
