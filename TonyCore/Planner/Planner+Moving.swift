import Foundation

/// The user moving a step of a day's plan.
extension Planner {
    /// Puts the step where the user put it, or at the first free minute after that is not past, on a meeting or on another
    /// active step. Its windows are not checked. The later steps of its task shift by as much, keeping their order and gaps.
    public static func move(
        _ item: DayPlan.Item,
        to start: Date,
        in plan: DayPlan,
        tasks: [TonyTask],
        context: DayContext,
        now: Date
    ) -> DayPlan {
        guard let task = tasks.first(where: { $0.id == item.taskID }), let stepIndex = task.steps.firstIndex(where: { $0.id == item.stepID }) else {
            return plan
        }
        let moving = Set(task.steps[stepIndex...].map(\.id))
        let blocked = blockedIntervals(for: item, in: plan, tasks: tasks, context: context)
        var newStart = max(start, now)
        // Each pass starts after one interval in the way; there are no more passes than intervals.
        for _ in 0...blocked.count {
            let interval = DateInterval(start: newStart, duration: item.interval.duration)
            guard let clash = blocked.first(where: { $0.overlaps(interval) }) else { break }
            newStart = clash.end
        }

        let shift = newStart.timeIntervalSince(item.interval.start)
        var plan = plan
        for index in plan.items.indices where plan.items[index].taskID == task.id && moving.contains(plan.items[index].stepID) {
            plan.items[index].interval = DateInterval(start: plan.items[index].interval.start.addingTimeInterval(shift), duration: plan.items[index].interval.duration)
        }
        return plan
    }

    /// Whether the step can be dropped to start at `start`: not before now, and not on a meeting.
    public static func canMove(_ item: DayPlan.Item, to start: Date, context: DayContext, now: Date) -> Bool {
        let interval = DateInterval(start: start, duration: item.interval.duration)
        return start >= now && !context.blocks.contains { $0.availability == .busy && $0.interval.overlaps(interval) }
    }

    /// The start of the nearest free slot, as long as the step, that ends by the time the step starts; nil when there is none
    /// between now and the step.
    public static func earlierSlot(for item: DayPlan.Item, in plan: DayPlan, tasks: [TonyTask], context: DayContext, now: Date) -> Date? {
        let blocked = blockedIntervals(for: item, in: plan, tasks: tasks, context: context)
        let duration = item.interval.duration
        let starts = ([item.interval.start] + blocked.map(\.start)).map { $0.addingTimeInterval(-duration) }
        return starts
            .filter { start in
                start >= max(now, context.interval.start) && start.addingTimeInterval(duration) <= item.interval.start
                    && !blocked.contains { $0.overlaps(DateInterval(start: start, duration: duration)) }
            }
            .max()
    }

    /// The start of the nearest free slot, as long as the step, that starts once the step ends; nil when there is none before the day ends.
    public static func laterSlot(for item: DayPlan.Item, in plan: DayPlan, tasks: [TonyTask], context: DayContext, now: Date) -> Date? {
        let blocked = blockedIntervals(for: item, in: plan, tasks: tasks, context: context)
        let duration = item.interval.duration
        let starts = [item.interval.end] + blocked.map(\.end)
        return starts
            .filter { start in
                start >= max(now, item.interval.end) && start.addingTimeInterval(duration) <= context.interval.end
                    && !blocked.contains { $0.overlaps(DateInterval(start: start, duration: duration)) }
            }
            .min()
    }

    /// Where the step cannot go: meetings, and for an active step the other active steps of other tasks.
    private static func blockedIntervals(for item: DayPlan.Item, in plan: DayPlan, tasks: [TonyTask], context: DayContext) -> [DateInterval] {
        let meetings = context.blocks.filter { $0.availability == .busy }.map(\.interval)
        guard isActive(item, in: tasks) else { return meetings }
        return meetings + plan.items.filter { $0.taskID != item.taskID && isActive($0, in: tasks) }.map(\.interval)
    }
}
