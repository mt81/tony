import Foundation

extension SchedulerCoordinator {
    /// Moves the step, on today or a later day, to start at `start`, on that day, or at the first free minute after it
    /// that is not past or on a meeting. The later steps of its task shift by as much, keeping their order and gaps.
    public func move(_ item: DayPlan.Item, to start: Date) async {
        await moveStep(item) { _, _, _ in start }
    }

    /// Moves the step to the nearest free slot of its day that ends before it starts.
    public func moveEarlier(_ item: DayPlan.Item) async {
        await moveStep(item) { item, plan, context in Scheduler.earlierSlot(for: item, in: plan, context: context, now: self.now()) }
    }

    /// Moves the step to the nearest free slot of its day that starts after it ends.
    public func moveLater(_ item: DayPlan.Item) async {
        await moveStep(item) { item, plan, context in Scheduler.laterSlot(for: item, in: plan, context: context, now: self.now()) }
    }

    /// Not that day: takes the task off the later day the item is on, to its next good day. A task with a deadline stays.
    public func notThatDay(_ item: DayPlan.Item) async {
        guard
            let task = current?.tasks.first(where: { $0.id == item.taskID }), task.mustHappenBy == nil,
            !calendar.isDate(item.interval.start, inSameDayAs: now())
        else { return }
        await editDecisions { decisions in
            decisions.editLaterDay(item.interval.start, at: self.now(), calendar: self.calendar) { day in
                day.pinned.removeAll { $0.taskID == task.id }
                day.refused.append(task.id)
            }
        }
    }

    /// Moves the step as it shows now to the start the slot gives it, from its day's plan and context, onto the day of that
    /// start; the step and the later steps of its task are pinned there.
    private func moveStep(_ item: DayPlan.Item, to slot: @escaping (DayPlan.Item, DayPlan, DayContext) -> Date?) async {
        guard
            let shown = current,
            let shownItem = shown.shownItem(item),
            let from = shown.week.days.firstIndex(where: { $0.plan.items.contains(shownItem) }),
            shown.contexts.indices.contains(from),
            let start = slot(shownItem, shown.week.days[from].plan, shown.contexts[from]),
            let to = shown.week.days.firstIndex(where: { calendar.isDate($0.date, inSameDayAs: start) })
        else { return }
        let steps = shown.moving(shownItem, shift: 0).steps
        let stepIDs = Set(steps.map(\.stepID))
        // The day's plan holds the moving steps, so they shift together and only the others are in the way.
        let plan = DayPlan(items: shown.week.days[to].plan.items.filter { $0.taskID != shownItem.taskID } + steps)
        let moved = Scheduler.move(shownItem, to: start, in: plan, tasks: shown.tasks, context: shown.contexts[to], now: now()).items
        await editDecisions { decisions in
            decisions.move(moved.filter { stepIDs.contains($0.stepID) }, from: shown.week.days[from].date, now: self.now(), calendar: self.calendar)
        }
    }
}

extension PlannedDay {
    /// The step as it shows now: on the day of the item's start, else on the first day that has it.
    func shownItem(_ item: DayPlan.Item) -> DayPlan.Item? {
        let items = week.days.flatMap(\.plan.items).filter { $0.stepID == item.stepID }
        return items.first { $0.interval.start == item.interval.start } ?? items.first
    }

    /// The step and the later steps of its task on the step's day, shifted by `shift`, with that day's index.
    func moving(_ item: DayPlan.Item, shift: TimeInterval) -> (from: Int, steps: [DayPlan.Item]) {
        let from = week.days.firstIndex { $0.plan.items.contains(item) } ?? 0
        let later = Set((tasks.first { $0.id == item.taskID }?.steps ?? []).drop { $0.id != item.stepID }.map(\.id))
        let steps = week.days[from].plan.items.filter { $0.taskID == item.taskID && later.contains($0.stepID) }.map { step in
            var step = step
            step.interval = DateInterval(start: step.interval.start.addingTimeInterval(shift), duration: step.interval.duration)
            return step
        }
        return (from, steps)
    }
}
