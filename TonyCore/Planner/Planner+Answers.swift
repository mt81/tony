import Foundation

/// What to record when the user answers: an item of today's plan, or yesterday's list.
extension Planner {
    /// The completions to record when the user answers an item. Plan again with them to get the new day.
    public static func completions(for action: PlanAction, on item: DayPlan.Item, of task: TonyTask, at now: Date) -> [Completion] {
        switch action {
        case .done:
            let stepDone = Completion(id: UUID(), taskID: task.id, stepID: item.stepID, date: now, outcome: .done)
            let taskDone = Completion(id: UUID(), taskID: task.id, date: now, outcome: .done)
            return item.stepID == task.steps.last?.id ? [stepDone, taskDone] : [stepDone]
        case .later:
            return [Completion(id: UUID(), taskID: task.id, stepID: item.stepID, date: now, outcome: .later)]
        case .notToday:
            return [Completion(id: UUID(), taskID: task.id, date: now, outcome: .notToday)]
        }
    }

    /// Yesterday's planned tasks that were neither done nor refused, in the order of the plan.
    public static func unchecked(in saved: SavedPlan?, yesterday: Date, tasks: [TonyTask], completions: [Completion], calendar: Calendar) -> [TonyTask] {
        guard let saved, calendar.isDate(saved.day, inSameDayAs: yesterday) else { return [] }
        let plan = DayPlan(items: saved.pinned)
        let answered = Set(
            completions
                .filter { calendar.isDate($0.date, inSameDayAs: yesterday) && $0.stepID == nil && ($0.outcome == .done || $0.outcome == .notToday) }
                .map(\.taskID)
        )
        var seen: Set<UUID> = []
        return plan.items.compactMap { item in
            guard seen.insert(item.taskID).inserted, !answered.contains(item.taskID) else { return nil }
            return tasks.first { $0.id == item.taskID }
        }
    }

    /// What to record for the tasks the user ticked in yesterday's list: each planned step done when it was planned to end,
    /// and the task done with its last one.
    public static func completions(forTicked taskIDs: Set<UUID>, in saved: SavedPlan, completions: [Completion]) -> [Completion] {
        let plan = DayPlan(items: saved.pinned)
        let doneStepIDs = Set(completions.filter { $0.outcome == .done }.compactMap(\.stepID))
        return taskIDs.sorted { $0.uuidString < $1.uuidString }.flatMap { taskID -> [Completion] in
            let items = plan.items.filter { $0.taskID == taskID }
            guard let last = items.map(\.interval.end).max() else { return [] }
            let steps = items.filter { !doneStepIDs.contains($0.stepID) }.map {
                Completion(id: UUID(), taskID: taskID, stepID: $0.stepID, date: $0.interval.end, outcome: .done)
            }
            return steps + [Completion(id: UUID(), taskID: taskID, date: last, outcome: .done)]
        }
    }
}
