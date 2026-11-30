import Foundation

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

    /// Places every remaining step of one task, or none of them when they cannot all fit in order.
    /// A step lasts as long as `durations` says, or its own duration when it says nothing.
    static func place(
        _ candidate: Candidate,
        completions: [Completion],
        context: DayContext,
        remainingContext: DayContext,
        occupied: [DateInterval],
        now: Date,
        durations: [UUID: TimeInterval] = [:]
    ) -> [DayPlan.Item] {
        let task = candidate.task
        let steps = candidate.remainingSteps
        let remainingIDs = Set(steps.map(\.id))
        func duration(_ step: Step) -> TimeInterval {
            durations[step.id] ?? step.duration
        }

        func slots(for step: Step) -> [DateInterval] {
            // Blocks next to each other in the same window are one slot: the lunch break does not stop a washing machine.
            let fitting = remainingContext.blocks.filter { fits(step, of: task, in: $0, conditions: context.conditions, minimumDuration: 0) }
            let joined = fitting.reduce(into: [(interval: DateInterval, window: Window)]()) { slots, block in
                if let last = slots.last, last.window == block.window, last.interval.end == block.interval.start {
                    slots[slots.count - 1].interval = DateInterval(start: last.interval.start, end: block.interval.end)
                } else {
                    slots.append((block.interval, block.window))
                }
            }
            return joined
                .flatMap { step.mode == .active ? $0.interval.subtracting(occupied) : [$0.interval] }
                .filter { $0.duration >= duration(step) }
        }

        // Backward: the latest start of each step that leaves room for the steps after it.
        var latestStarts: [UUID: Date] = [:]
        var bound = Date.distantFuture
        for (index, step) in steps.enumerated().reversed() {
            let latestStart = slots(for: step)
                .compactMap { slot -> Date? in
                    let start = min(slot.end, bound).addingTimeInterval(-duration(step))
                    return start >= slot.start ? start : nil
                }
                .max()
            guard let latestStart else { return [] }
            latestStarts[step.id] = latestStart
            if index > 0 {
                bound = latestStart.addingTimeInterval(-steps[index - 1].minimumGapToNextStep)
            }
        }

        // Forward: each step at its earliest fit, after the step before it has finished.
        var items: [DayPlan.Item] = []
        var cursor = now
        for step in task.steps {
            if let done = completions.last(where: { $0.stepID == step.id && $0.outcome == .done }) {
                let runsOnItsOwn = step.mode == .background ? duration(step) : 0
                cursor = max(cursor, done.date.addingTimeInterval(runsOnItsOwn + step.minimumGapToNextStep))
                continue
            }
            guard remainingIDs.contains(step.id), let latestStart = latestStarts[step.id] else { continue }

            let postponedUntil = completions
                .last { $0.stepID == step.id && $0.outcome == .later }
                .flatMap { later in context.blocks.first { $0.interval.start <= later.date && later.date < $0.interval.end } }
                .map(\.interval.end)
            let notBefore = max(cursor, postponedUntil ?? cursor)
            let start = slots(for: step)
                .compactMap { slot -> Date? in
                    let start = max(slot.start, notBefore)
                    return start.addingTimeInterval(duration(step)) <= slot.end ? start : nil
                }
                .min()
            guard let start, start <= latestStart else { return [] }

            let interval = DateInterval(start: start, duration: duration(step))
            items.append(
                DayPlan.Item(
                    taskID: task.id,
                    stepID: step.id,
                    interval: interval,
                    latestStart: latestStart,
                    reason: reason(for: step, of: task, at: interval, in: context)
                )
            )
            cursor = interval.end.addingTimeInterval(step.minimumGapToNextStep)
        }
        return items
    }

    private static func reason(for step: Step, of task: TonyTask, at interval: DateInterval, in context: DayContext) -> DayPlan.Reason {
        if task.requirements.merged(with: step.requirements).windows == [.evening] {
            return .needsEvening
        }
        let busyBlocks = context.blocks.filter { $0.availability == .busy }
        if busyBlocks.contains(where: { $0.interval.end == interval.start }) {
            return .afterBlock
        }
        let containingBlock = context.blocks.first { $0.interval.start <= interval.start && interval.start < $0.interval.end }
        if let containingBlock, busyBlocks.contains(where: { $0.interval.start == containingBlock.interval.end }) {
            return .beforeBlock
        }
        return .earliestFit
    }

    /// Places the task's steps at the speed of the charge they start with, to the minute.
    static func placeAtTheirSpeed(
        _ candidate: Candidate,
        completions: [Completion],
        context: DayContext,
        remainingContext: DayContext,
        occupied: [DateInterval],
        now: Date,
        forecast: EnergyForecast,
        configuration: EnergyConfiguration
    ) -> [DayPlan.Item] {
        let atFullSpeed = place(candidate, completions: completions, context: context, remainingContext: remainingContext, occupied: occupied, now: now)
        var durations: [UUID: TimeInterval] = [:]
        for item in atFullSpeed {
            guard let step = candidate.task.steps.first(where: { $0.id == item.stepID }), step.mode == .active else { continue }
            durations[step.id] = stretched(step.duration, atCharge: forecast.charge(at: item.interval.start), configuration)
        }
        let atTheirSpeed = place(candidate, completions: completions, context: context, remainingContext: remainingContext, occupied: occupied, now: now, durations: durations)
        return atTheirSpeed.isEmpty ? atFullSpeed : atTheirSpeed
    }

    static func stretched(_ duration: TimeInterval, atCharge charge: Double?, _ configuration: EnergyConfiguration) -> TimeInterval {
        (EnergyModel.duration(of: duration, atCharge: charge ?? 100, configuration) / 60).rounded() * 60
    }

    /// The first day after `index` on which the task is still due, fits, and meets its deadline; nil when there is none.
    static func nextLaterDay(for task: TonyTask, after index: Int, days: [DayContext], completions: [Completion], calendar: Calendar) -> Int? {
        let lastDay = task.mustHappenBy.map { calendar.startOfDay(for: $0) }
        return days.indices.first { later in
            guard later > index else { return false }
            let context = days[later]
            let day = context.interval.start
            if let lastDay, day > lastDay {
                return false
            }
            return task.isDue(completions: completions, on: day, calendar: calendar)
                && task.steps.allSatisfy { step in context.blocks.contains { fits(step, of: task, in: $0, conditions: context.conditions) } }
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

extension DayContext {
    /// The same day with everything before `now` cut off.
    func remaining(from now: Date) -> DayContext {
        var remaining = self
        remaining.blocks = blocks.compactMap { block in
            guard block.interval.end > now else { return nil }
            var block = block
            block.interval = DateInterval(start: max(block.interval.start, now), end: block.interval.end)
            return block
        }
        return remaining
    }
}

extension DateInterval {
    /// The parts of this interval that none of the others cover, in order.
    func subtracting(_ others: [DateInterval]) -> [DateInterval] {
        var parts: [DateInterval] = []
        var cursor = start
        for other in others.sorted(by: { $0.start < $1.start }) where other.end > cursor && other.start < end {
            if other.start > cursor {
                parts.append(DateInterval(start: cursor, end: other.start))
            }
            cursor = max(cursor, other.end)
        }
        if cursor < end {
            parts.append(DateInterval(start: cursor, end: end))
        }
        return parts
    }
}
