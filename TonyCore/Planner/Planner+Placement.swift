import Foundation

extension Planner {
    /// Places every remaining step of one task in order: each at the first free time after the step before it and its gap,
    /// lasting as long as the charge at its start makes it. None of them when one does not fit.
    static func place(
        _ candidate: Candidate,
        completions: [Completion],
        context: DayContext,
        remainingContext: DayContext,
        occupied: [DateInterval],
        now: Date,
        forecast: EnergyForecast,
        configuration: EnergyConfiguration
    ) -> [DayPlan.Item] {
        let task = candidate.task
        let remainingIDs = Set(candidate.remainingSteps.map(\.id))
        var items: [DayPlan.Item] = []
        var cursor = now
        for step in task.steps {
            if let done = completions.last(where: { $0.stepID == step.id && $0.outcome == .done }) {
                let runsOnItsOwn = step.mode == .background ? step.duration : 0
                cursor = max(cursor, done.date.addingTimeInterval(runsOnItsOwn + step.minimumGapToNextStep))
                continue
            }
            guard remainingIDs.contains(step.id) else { continue }

            let notBefore = max(cursor, postponedUntil(step.id, completions: completions, context: context) ?? cursor)
            let placed = slots(for: step, of: task, in: remainingContext, conditions: context.conditions, occupied: occupied)
                .compactMap { slot -> DateInterval? in
                    let start = max(slot.start, notBefore)
                    let duration = step.mode == .active ? stretched(step.duration, atCharge: forecast.charge(at: start), configuration) : step.duration
                    let interval = DateInterval(start: start, duration: duration)
                    return interval.end <= slot.end ? interval : nil
                }
                .min { $0.start < $1.start }
            guard let placed else { return [] }

            items.append(DayPlan.Item(taskID: task.id, stepID: step.id, interval: placed, reason: reason(for: step, of: task, at: placed, in: context)))
            cursor = placed.end.addingTimeInterval(step.minimumGapToNextStep)
        }
        return items
    }

    /// After Later, a step waits until the end of the block it was postponed in; nil when it was not postponed today.
    static func postponedUntil(_ stepID: UUID, completions: [Completion], context: DayContext) -> Date? {
        completions.last { $0.stepID == stepID && $0.outcome == .later }
            .flatMap { later in context.blocks.first { $0.interval.contains(later.date) } }
            .map(\.interval.end)
    }

    /// Where the step can go: the free time of the blocks that meet its requirements, blocks next to each other in the same
    /// window joined (the lunch break does not stop a washing machine), less the other active steps for an active one.
    private static func slots(for step: Step, of task: TonyTask, in context: DayContext, conditions: DayConditions, occupied: [DateInterval]) -> [DateInterval] {
        let fitting = context.blocks.filter { fits(step, of: task, in: $0, conditions: conditions, minimumDuration: 0) }
        let joined = fitting.reduce(into: [(interval: DateInterval, window: Window)]()) { slots, block in
            if let last = slots.last, last.window == block.window, last.interval.end == block.interval.start {
                slots[slots.count - 1].interval = DateInterval(start: last.interval.start, end: block.interval.end)
            } else {
                slots.append((block.interval, block.window))
            }
        }
        return joined.flatMap { step.mode == .active ? $0.interval.subtracting(occupied) : [$0.interval] }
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
