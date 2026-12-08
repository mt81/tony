import Foundation

extension SchedulerTask {
    /// The same task with nothing after it.
    var alone: SchedulerTask {
        with(next: .some(nil))
    }
}

/// The undone sets, each as its tasks in order, unlinked, by set.
struct TaskSets: Sendable {
    private var sets: [UUID: [SchedulerTask]] = [:]

    /// The sets of the first undone tasks of the scheduler list.
    init(heads: [SchedulerTask]) {
        for head in heads {
            sets[head.setID] = head.chain.map(\.alone)
        }
    }

    /// Every task, by time.
    var tasks: [SchedulerTask] {
        sets.values.flatMap { $0 }.sorted { ($0.scheduledAt, $0.id.uuidString) < ($1.scheduledAt, $1.id.uuidString) }
    }

    /// The scheduler list: each set linked from its first task, by time.
    var heads: [SchedulerTask] {
        sets.values.compactMap { SchedulerTask.linked($0) }.sorted { ($0.scheduledAt, $0.id.uuidString) < ($1.scheduledAt, $1.id.uuidString) }
    }

    var setIDs: [UUID] {
        sets.values.compactMap(\.first).sorted { ($0.scheduledAt, $0.id.uuidString) < ($1.scheduledAt, $1.id.uuidString) }.map(\.setID)
    }

    subscript(setID: UUID) -> [SchedulerTask] {
        sets[setID] ?? []
    }

    /// The set of the task, when it has one.
    func set(ofTask taskID: UUID) -> [SchedulerTask]? {
        sets.values.first { $0.first?.taskID == taskID }
    }

    /// The set that holds the scheduler task.
    func set(containing id: UUID) -> [SchedulerTask]? {
        sets.values.first { $0.contains { $0.id == id } }
    }

    mutating func store(_ set: [SchedulerTask]) {
        guard let first = set.first else { return }
        sets[first.setID] = set
    }

    /// Each task takes the place of the one with its id.
    mutating func replace(_ changed: [SchedulerTask]) {
        for task in changed {
            guard let index = sets[task.setID]?.firstIndex(where: { $0.id == task.id }) else { continue }
            sets[task.setID]?[index] = task
        }
    }

    mutating func remove(setID: UUID) {
        sets[setID] = nil
    }

    /// Where the tasks that are not `excluded` sit within `day`.
    func intervals(in day: DateInterval, excluding excluded: Set<UUID>) -> [DateInterval] {
        sets.values.flatMap { $0 }
            .filter { !excluded.contains($0.id) && $0.interval.overlaps(day) }
            .map(\.interval)
    }
}
