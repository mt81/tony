import Foundation

/// What the user's actions on the schedule read: the days and the undone tasks. Each returns the tasks it changes, with
/// new times; the tasks of the set acted on are marked placed by the user, and nothing else about a task changes.
struct Agenda {
    let days: [DayContext]
    let sets: TaskSets
    let now: Date
    let calendar: Calendar

    // MARK: Moving

    /// The task and the ones after it in its set, shifted so the task starts exactly at the time the user chose, even in the
    /// past, on a meeting or on another task.
    func moved(_ task: SchedulerTask, to start: Date) -> [SchedulerTask] {
        guard let set = sets.set(containing: task.id), let index = set.firstIndex(where: { $0.id == task.id }) else { return [] }
        let shift = start.timeIntervalSince(task.scheduledAt)
        return set[index...].map { $0.with(scheduledAt: $0.scheduledAt.addingTimeInterval(shift), placement: .user) }
    }

    // MARK: Answering

    /// Not that day: the set's tasks take the earliest fitting time of the next day they fit on after day `index`, clear of
    /// the tasks that started before it, and the tasks that day from there on move later to keep their order and not overlap.
    func sentToNextDay(_ set: [SchedulerTask], after index: Int, notBefore: Date) -> [SchedulerTask] {
        let ids = Set(set.map(\.id))
        let others = sets.tasks.filter { !ids.contains($0.id) }
        let fixed = others.filter { !$0.isMovable(at: now) }.map(\.interval)
        let movable = others.filter { $0.isMovable(at: now) }
        guard let placed = firstFitClearOfStarted(set, from: index + 1, notBefore: notBefore, fixed: fixed, movable: movable) else {
            return []
        }
        return byUser(settled(placed + pushed(after: placed, excluding: ids)), setID: set.first?.setID)
    }

    /// Add to today: the set goes to today's first free slot that fits its windows, else the first free slot.
    func addedToToday(_ set: [SchedulerTask], notBefore: Date) -> [SchedulerTask] {
        guard let today = days.first else { return [] }
        let start = max(now, notBefore)
        let room = DayRoom(context: today.remaining(from: start), occupied: outsideIntervals(of: set), stretch: nil)
        guard let placed = room.layOut(set, notBefore: start) ?? room.layOut(set, notBefore: start, ignoringRequirements: true) else {
            return []
        }
        return byUser(settled(placed), setID: set.first?.setID)
    }

    // MARK: Helpers

    /// The tasks of the set acted on marked placed by the user; the others, pushed out of its way, as they are.
    private func byUser(_ tasks: [SchedulerTask], setID: UUID?) -> [SchedulerTask] {
        tasks.map { $0.setID == setID ? $0.with(placement: .user) : $0 }
    }

    private func outsideIntervals(of set: [SchedulerTask]) -> [DateInterval] {
        let ids = Set(set.map(\.id))
        return sets.tasks.filter { !ids.contains($0.id) }.map(\.interval)
    }

    /// The first fit that is also clear of the movable tasks starting before it. Each task added to the blocked time can only
    /// push the fit later, so the search ends.
    private func firstFitClearOfStarted(
        _ tasks: [SchedulerTask],
        from index: Int,
        notBefore: Date,
        fixed: [DateInterval],
        movable: [SchedulerTask]
    ) -> [SchedulerTask]? {
        var started: [DateInterval] = []
        while let placed = firstFit(tasks, from: index, notBefore: notBefore, occupied: fixed + started) {
            guard let start = placed.first?.scheduledAt else { return placed }
            let startedBefore = movable.filter { $0.scheduledAt < start }.map(\.interval)
            if startedBefore.count == started.count { return placed }
            started = startedBefore
        }
        return nil
    }

    /// The tasks in order at the earliest fitting times of the first day, from day `index`, where they all fit, by the
    /// earliest end date among them.
    private func firstFit(_ tasks: [SchedulerTask], from index: Int, notBefore: Date, occupied: [DateInterval]) -> [SchedulerTask]? {
        guard index < days.count else { return nil }
        let end = tasks.compactMap(\.end).min() ?? .distantFuture
        for dayIndex in index..<days.count {
            let day = days[dayIndex]
            guard day.interval.start < end else { return nil }
            guard tasks.allSatisfy({ $0.requirements.allows(day.interval.start, calendar: calendar) }) else { continue }
            let from = max(notBefore, day.interval.start)
            let room = DayRoom(context: day.remaining(from: from), occupied: occupied, stretch: nil)
            if let placed = room.layOut(tasks, notBefore: from), placed.allSatisfy({ $0.interval.end <= end }) {
                return placed
            }
        }
        return nil
    }

    /// The tasks of the day of `placed` that start at or after it move later, in order, as far as it takes not to overlap it.
    private func pushed(after placed: [SchedulerTask], excluding ids: Set<UUID>) -> [SchedulerTask] {
        guard let first = placed.first, let index = days.firstIndex(where: { $0.interval.holds(first.scheduledAt) }) else { return [] }
        let later = sets.tasks.filter {
            !ids.contains($0.id) && $0.isMovable(at: now) && days[index].interval.holds($0.scheduledAt) && $0.scheduledAt >= first.scheduledAt
        }
        let laterIDs = Set(later.map(\.id))
        var cursor = placed.map(\.interval.end).max() ?? first.scheduledAt
        var moved: [SchedulerTask] = []
        for task in later where task.scheduledAt < cursor {
            let blocked = sets.tasks.filter { !laterIDs.contains($0.id) && !ids.contains($0.id) }.map(\.interval)
                + placed.map(\.interval)
                + moved.map(\.interval)
            guard let new = firstFit([task], from: index, notBefore: cursor, occupied: blocked)?.first else { continue }
            moved.append(new)
            cursor = new.interval.end
        }
        return moved
    }

    /// The changes, with the tasks after each changed one pushed as far as their sets' waits need.
    private func settled(_ changes: [SchedulerTask]) -> [SchedulerTask] {
        var changed = sets
        changed.replace(changes)
        let setIDs = Set(changes.map(\.setID))
        for setID in setIDs {
            changed.store(Scheduler.keepingWaits(changed[setID]))
        }
        return setIDs.flatMap { setID in zip(sets[setID], changed[setID]).filter { $0 != $1 }.map(\.1) }
    }
}

extension SchedulerTask {
    /// The time it must be done by, if any.
    var end: Date? {
        if case .flexible(_, let by) = timing { by } else { nil }
    }
}

extension Scheduler {
    /// The tasks in order, each pushed later, when it must, to start after the wait of the one before it, and the first
    /// not before `notBefore`. A task at a set time or placed by the user stays.
    static func keepingWaits(_ tasks: [SchedulerTask], notBefore: Date? = nil) -> [SchedulerTask] {
        var earliest = notBefore
        return tasks.map { task in
            var kept = task
            if let earliest, task.scheduledAt < earliest, case .flexible = task.timing, task.placement != .user {
                kept = task.with(scheduledAt: earliest)
            }
            earliest = kept.nextStart
            return kept
        }
    }
}

extension Scheduler {
    /// When the next task of a set may start, after the tasks of it already done and their waits.
    static func waitAfterDone(_ setID: UUID, in log: [SchedulerTask]) -> Date? {
        log.filter { $0.setID == setID }.compactMap { $0.completedAt?.addingTimeInterval($0.minimumGapToNextStep) }.max()
    }
}
