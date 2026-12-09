import Foundation

extension SchedulerCoordinator {
    /// Answers a scheduled item. Done takes the task to the log; not today sends its set to the next day that fits. Each changes
    /// only the times it touches.
    public func record(_ action: PlanAction, on item: DayPlan.Item) async throws {
        switch action {
        case .done: try await complete(item.schedulerTaskID)
        case .notToday: await refuse(item)
        }
    }

    /// Takes a task back from the log into its set, at the time it had, not done. When it was the set's last task, the set
    /// made since for the next time is deleted. Throws `laterStepDone` when a later step of its set is done.
    public func uncheck(_ entry: SchedulerTask) async throws {
        var sets = TaskSets(heads: try await repository.schedulerTasks())
        let log = try await repository.taskLog()
        guard !log.contains(where: { $0.setID == entry.setID && $0.scheduledAt > entry.scheduledAt }) else {
            throw SchedulerRefusal.laterStepDone
        }
        var set = sets[entry.setID]
        if set.isEmpty, let newer = sets.set(ofTask: entry.taskID)?.first, !log.contains(where: { $0.setID == newer.setID }) {
            sets.remove(setID: newer.setID)
        }
        set.append(entry.with(completedAt: .some(nil)))
        sets.store(set.sorted { $0.scheduledAt < $1.scheduledAt })
        try await changing {
            try await repository.undo(entry)
            try await repository.save(sets.heads)
        }
        await update()
    }

    /// Counts every undone task of the task's set done now.
    public func markDone(_ taskID: UUID) async throws {
        var sets = TaskSets(heads: try await repository.schedulerTasks())
        let log = try await repository.taskLog()
        var found = sets.set(ofTask: taskID)
        if found == nil {
            found = await newSet(for: taskID, sets: sets, log: log)
        }
        guard let set = found, let setID = set.first?.setID else { return }
        let date = now()
        sets.remove(setID: setID)
        try await changing {
            for task in set {
                try await repository.complete(task.with(completedAt: date))
            }
            try await repository.save(sets.heads)
        }
        await update()
    }

    /// Puts the task's set at today's first free slot that fits its windows, else the first free slot, even over budget.
    public func addToToday(_ taskID: UUID) async {
        guard let current, let heads = try? await repository.schedulerTasks() else { return }
        let log = (try? await repository.taskLog()) ?? []
        var sets = TaskSets(heads: heads)
        var found = sets.set(ofTask: taskID)
        if found == nil {
            found = await newSet(for: taskID, sets: sets, log: log)
        }
        guard let set = found, let setID = set.first?.setID else { return }
        sets.store(set)
        let agenda = Agenda(days: current.contexts, sets: sets, now: now(), calendar: calendar)
        await keep(agenda.addedToToday(set, notBefore: Scheduler.waitAfterDone(setID, in: log) ?? .distantPast), in: sets)
    }

    /// Done: the task goes to the log, and the tasks after it in its set move later when they must to keep their waits.
    private func complete(_ id: UUID) async throws {
        var sets = TaskSets(heads: try await repository.schedulerTasks())
        guard let set = sets.set(containing: id), let index = set.firstIndex(where: { $0.id == id }) else { return }
        let date = now()
        let done = set[index].with(completedAt: date)
        var rest = set
        rest.remove(at: index)
        let waited = Scheduler.keepingWaits(Array(rest[index...]), notBefore: date.addingTimeInterval(done.minimumGapToNextStep))
        let kept = Array(rest[..<index]) + waited
        if kept.isEmpty {
            sets.remove(setID: done.setID)
        } else {
            sets.store(kept)
        }
        try await changing {
            try await repository.complete(done)
            try await repository.save(sets.heads)
        }
        await update()
    }

    /// A new set for a task that has none, as the scheduler would make it; nil when it is not due again, as a one-time task done.
    private func newSet(for taskID: UUID, sets: TaskSets, log: [SchedulerTask]) async -> [SchedulerTask]? {
        guard
            let task = (try? await repository.tasks())?.first(where: { $0.id == taskID }),
            task.dueDay(history: TaskHistory(log: log, scheduled: sets.tasks), calendar: calendar) != nil,
            let head = task.schedulerSet(setID: UUID(), scheduledAt: now())
        else { return nil }
        return head.chain.map(\.alone)
    }
}
