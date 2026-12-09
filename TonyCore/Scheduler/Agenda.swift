import Foundation

/// What the user's actions on the schedule read: the days and the undone tasks. Each returns the tasks it changes, with
/// new times; the tasks of the set acted on are marked placed by the user, and nothing else about a task changes.
struct Agenda {
    let days: [DayContext]
    let sets: TaskSets
    let now: Date
    let calendar: Calendar

    // MARK: Moving

    /// The task and the ones after it in its set, at the start the user chose, or at the first free minute after it that
    /// is not past, on a meeting or on a task of another set. Windows are not checked.
    func moved(_ task: SchedulerTask, to start: Date) -> [SchedulerTask] {
        guard let set = sets.set(containing: task.id), let index = set.firstIndex(where: { $0.id == task.id }) else { return [] }
        let blocked = blocked(outside: task.setID).sorted { $0.start < $1.start }
        var newStart = max(start, now)
        // Each pass starts after one interval in the way; there are no more passes than intervals.
        for _ in 0...blocked.count {
            guard let clash = blocked.first(where: { $0.overlaps(DateInterval(start: newStart, duration: task.duration)) }) else { break }
            newStart = clash.end
        }
        let shift = newStart.timeIntervalSince(task.scheduledAt)
        return set[index...].map { $0.with(scheduledAt: $0.scheduledAt.addingTimeInterval(shift), placedByUser: true) }
    }

    /// The start of the nearest free slot, as long as the task, that ends by the time the task starts; nil when there is none
    /// between now and the task.
    func earlierStart(for task: SchedulerTask) -> Date? {
        guard let day = day(of: task) else { return nil }
        let blocked = blocked(outside: task.setID)
        let starts = ([task.scheduledAt] + blocked.map(\.start)).map { $0.addingTimeInterval(-task.duration) }
        return starts
            .filter { start in
                start >= max(now, day.start) && start.addingTimeInterval(task.duration) <= task.scheduledAt
                    && !blocked.contains { $0.overlaps(DateInterval(start: start, duration: task.duration)) }
            }
            .max()
    }

    /// The start of the nearest free slot, as long as the task, that starts once the task ends; nil when there is none before the day ends.
    func laterStart(for task: SchedulerTask) -> Date? {
        guard let day = day(of: task) else { return nil }
        let blocked = blocked(outside: task.setID)
        let starts = [task.interval.end] + blocked.map(\.end)
        return starts
            .filter { start in
                start >= max(now, task.interval.end) && start.addingTimeInterval(task.duration) <= day.end
                    && !blocked.contains { $0.overlaps(DateInterval(start: start, duration: task.duration)) }
            }
            .min()
    }

    // MARK: Answering

    /// Later: the task goes to the first free time that fits after the block it is in.
    func postponed(_ task: SchedulerTask) -> [SchedulerTask] {
        guard let index = days.firstIndex(where: { $0.interval.holds(task.scheduledAt) }) else { return [] }
        let block = days[index].blocks.first { $0.interval.holds(task.scheduledAt) }
        let outside = outsideIntervals(of: [task])
        guard let placed = firstFit([task], from: index, notBefore: max(now, block?.interval.end ?? task.interval.end), occupied: outside) else {
            return []
        }
        return byUser(settled(placed), setID: task.setID)
    }

    /// Not that day: the set's tasks take the earliest fitting time of the next day they fit on after day `index`, and the
    /// tasks that day from there on move later to keep their order and not overlap.
    func sentToNextDay(_ set: [SchedulerTask], after index: Int, notBefore: Date) -> [SchedulerTask] {
        let ids = Set(set.map(\.id))
        let fixed = sets.tasks.filter { !ids.contains($0.id) && !$0.isMovable(at: now) }.map(\.interval)
        guard let placed = firstFit(set, from: index + 1, notBefore: notBefore, occupied: fixed) else { return [] }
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
        tasks.map { $0.setID == setID ? $0.with(placedByUser: true) : $0 }
    }

    private func day(of task: SchedulerTask) -> DateInterval? {
        days.first { $0.interval.holds(task.scheduledAt) }?.interval
    }

    /// Meetings and the tasks of other sets.
    private func blocked(outside setID: UUID) -> [DateInterval] {
        days.flatMap { $0.blocks.filter { $0.availability == .busy }.map(\.interval) }
            + sets.tasks.filter { $0.setID != setID }.map(\.interval)
    }

    private func outsideIntervals(of set: [SchedulerTask]) -> [DateInterval] {
        let ids = Set(set.map(\.id))
        return sets.tasks.filter { !ids.contains($0.id) }.map(\.interval)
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

private extension SchedulerTask {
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
            if let earliest, task.scheduledAt < earliest, case .flexible = task.timing, !task.placedByUser {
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
