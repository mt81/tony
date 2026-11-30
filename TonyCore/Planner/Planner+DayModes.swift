import Foundation

/// Skip today and Keep today lighter, and their Undo.
extension Planner {
    /// Turns the mode on over the week: the tasks it leaves out of today go to their cheapest later day.
    public static func apply(
        _ mode: DayMode,
        to week: WeekPlan,
        tasks: [TonyTask],
        completions: [Completion],
        days: [DayContext],
        energy: EnergyContext,
        calendar: Calendar,
        configuration: PlannerConfiguration
    ) -> WeekPlan {
        guard let today = week.days.first, let context = days.first else { return week }
        var taskIDs: [UUID] = []
        for item in today.plan.items where !taskIDs.contains(item.taskID) {
            taskIDs.append(item.taskID)
        }
        func hasDeadline(_ taskID: UUID) -> Bool {
            tasks.first { $0.id == taskID }?.mustHappenBy != nil
        }

        let leaving: [UUID] =
            switch mode {
            case .skip:
                taskIDs.filter { !hasDeadline($0) }
            case .lighter:
                lighterLeaves(taskIDs, plan: today.plan, hasDeadline: hasDeadline, tasks: tasks, completions: completions, context: context, calendar: calendar, configuration: configuration)
            }
        var week = week
        for taskID in leaving {
            week = moveToLaterDay(taskID, in: week, tasks: tasks, completions: completions, days: days, energy: energy, calendar: calendar, configuration: configuration)
        }
        week.days[0].plan = charged(week.days[0].plan, tasks: tasks, day: context.interval, energy: energy, calendar: calendar, configuration: configuration)
        return week
    }

    /// The tasks Keep today lighter takes off today: tasks are kept by score, those with a deadline first, while their active
    /// time and what was done today fit in half of the day's free time between waking and bedtime; from the first that does not, the rest leave.
    private static func lighterLeaves(
        _ taskIDs: [UUID],
        plan: DayPlan,
        hasDeadline: (UUID) -> Bool,
        tasks: [TonyTask],
        completions: [Completion],
        context: DayContext,
        calendar: Calendar,
        configuration: PlannerConfiguration
    ) -> [UUID] {
        let day = context.interval
        let freeTime = context.blocks
            .filter { $0.availability == .free && $0.window != .night }
            .reduce(0) { $0 + $1.interval.duration }
        let doneTime = completions
            .filter { $0.outcome == .done && calendar.isDate($0.date, inSameDayAs: day.start) }
            .compactMap { completion -> TimeInterval? in
                let step = tasks.first { $0.id == completion.taskID }?.steps.first { $0.id == completion.stepID }
                return step?.mode == .active ? step?.duration : nil
            }
            .reduce(0, +)
        func activeTime(_ taskID: UUID) -> TimeInterval {
            plan.items.filter { $0.taskID == taskID && isActive($0, in: tasks) }.reduce(0) { $0 + $1.interval.duration }
        }

        let ranked = candidates(
            tasks: tasks.filter { taskIDs.contains($0.id) },
            completions: completions,
            context: context,
            now: day.start,
            calendar: calendar,
            configuration: configuration
        ).map(\.task.id)
        let byScore = ranked + taskIDs.filter { !ranked.contains($0) }
        let ordered = byScore.filter(hasDeadline) + byScore.filter { !hasDeadline($0) }

        var used = doneTime
        var leaving: [UUID] = []
        for taskID in ordered {
            if hasDeadline(taskID) {
                used += activeTime(taskID)
            } else if leaving.isEmpty, used + activeTime(taskID) <= freeTime / 2 {
                used += activeTime(taskID)
            } else {
                leaving.append(taskID)
            }
        }
        return leaving
    }

    /// The week from before the mode, without the steps done since, and with the tasks added to today since.
    public static func undoMode(
        before: WeekPlan,
        current: WeekPlan,
        tasks: [TonyTask],
        completions: [Completion],
        context: DayContext,
        now: Date,
        energy: EnergyContext,
        calendar: Calendar,
        configuration: PlannerConfiguration
    ) -> WeekPlan {
        guard let beforeToday = before.days.first?.plan, let currentToday = current.days.first?.plan else { return before }
        let todays = completions.filter { $0.outcome == .done && calendar.isDate($0.date, inSameDayAs: context.interval.start) }
        let doneTaskIDs = Set(todays.filter { $0.stepID == nil }.map(\.taskID))
        let doneStepIDs = Set(todays.compactMap(\.stepID))
        let beforeTaskIDs = Set(beforeToday.items.map(\.taskID))
        var added: [UUID] = []
        for item in currentToday.items where !beforeTaskIDs.contains(item.taskID) && !added.contains(item.taskID) {
            added.append(item.taskID)
        }
        let isDone = { (item: DayPlan.Item) in doneTaskIDs.contains(item.taskID) || doneStepIDs.contains(item.stepID) }
        if added.isEmpty, !beforeToday.items.contains(where: isDone) {
            return before
        }
        var week = before
        week.days[0].plan.items.removeAll(where: isDone)
        week.days[0].plan = charged(week.days[0].plan, tasks: tasks, day: context.interval, energy: energy, calendar: calendar, configuration: configuration)
        for taskID in added {
            week = addToToday(taskID, in: week, tasks: tasks, completions: completions, context: context, now: now, energy: energy, calendar: calendar, configuration: configuration)
        }
        return week
    }
}
