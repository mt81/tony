import Foundation

/// The changes a saved plan goes through: the user's answers and the calendar's changes move only what they touch.
extension Planner {
    /// Places the given tasks of a day's plan again, from `now`, around the rest of the plan, which stays as it is.
    /// The energy budget is not checked: the user or the calendar asked for it.
    public static func placeAgain(
        _ taskIDs: Set<UUID>,
        in plan: DayPlan,
        tasks: [TonyTask],
        completions: [Completion],
        context: DayContext,
        now: Date,
        energy: EnergyContext,
        calendar: Calendar,
        configuration: PlannerConfiguration
    ) -> DayPlan {
        let day = context.interval
        let from = min(max(now, day.start), day.end)
        let remainingContext = context.remaining(from: from)
        var items = plan.items.filter { !taskIDs.contains($0.taskID) }
        var occupied = items.filter { isActive($0, in: tasks) }.map(\.interval)
        func forecast() -> EnergyForecast {
            dayForecast(items, tasks: tasks, day: day, energy: energy, calendar: calendar, configuration: configuration)
        }

        let todays = completions.filter { calendar.isDate($0.date, inSameDayAs: from) }
        let candidates = Planner.candidates(
            tasks: tasks.filter { taskIDs.contains($0.id) },
            completions: completions,
            context: remainingContext,
            now: from,
            calendar: calendar,
            configuration: configuration
        )
        for candidate in candidates {
            let placed = placeAtTheirSpeed(
                candidate,
                completions: todays.filter { $0.taskID == candidate.task.id },
                context: context,
                remainingContext: remainingContext,
                occupied: occupied,
                now: from,
                forecast: forecast(),
                configuration: configuration.energy
            )
            items += placed
            occupied += placed.filter { isActive($0, in: tasks) }.map(\.interval)
        }
        return charged(DayPlan(items: items, rests: plan.rests, movedForEnergy: plan.movedForEnergy, leftToday: plan.leftToday), tasks: tasks, day: day, energy: energy, calendar: calendar, configuration: configuration)
    }

    /// Puts the task in today's first slot that fits its windows, or else in the first free slot, around the rest of the plan,
    /// and takes it off the later days. The task need not be due, and the budget is not checked: the user asked for it.
    public static func addToToday(
        _ taskID: UUID,
        in week: WeekPlan,
        tasks: [TonyTask],
        completions: [Completion],
        context: DayContext,
        now: Date,
        energy: EnergyContext,
        calendar: Calendar,
        configuration: PlannerConfiguration
    ) -> WeekPlan {
        guard let task = tasks.first(where: { $0.id == taskID }), !week.days.isEmpty else { return week }
        var week = week
        for index in week.days.indices.dropFirst() {
            week.days[index].plan.items.removeAll { $0.taskID == taskID }
        }
        let plan = week.days[0].plan
        guard !plan.items.contains(where: { $0.taskID == taskID }) else { return week }

        let day = context.interval
        let from = min(max(now, day.start), day.end)
        let remainingContext = context.remaining(from: from)
        let occupied = plan.items.filter { isActive($0, in: tasks) }.map(\.interval)
        let todays = completions.filter { $0.taskID == taskID && calendar.isDate($0.date, inSameDayAs: from) }
        let doneStepIDs = Set(todays.filter { $0.outcome == .done }.compactMap(\.stepID))
        let forecast = dayForecast(plan.items, tasks: tasks, day: day, energy: energy, calendar: calendar, configuration: configuration)
        func placed(_ task: TonyTask) -> [DayPlan.Item] {
            let candidate = Candidate(
                task: task,
                remainingSteps: task.steps.filter { !doneStepIDs.contains($0.id) },
                score: 0,
                hasDeadline: task.mustHappenBy != nil
            )
            return placeAtTheirSpeed(candidate, completions: todays, context: context, remainingContext: remainingContext, occupied: occupied, now: from, forecast: forecast, configuration: configuration.energy)
        }
        var inAnyWindow = task
        inAnyWindow.requirements.windows = []
        for index in inAnyWindow.steps.indices {
            inAnyWindow.steps[index].requirements.windows = []
        }
        let items = placed(task).nonEmpty ?? placed(inAnyWindow)
        week.days[0].plan = charged(
            DayPlan(items: plan.items + items, rests: plan.rests, movedForEnergy: plan.movedForEnergy, leftToday: plan.leftToday),
            tasks: tasks,
            day: day,
            energy: energy,
            calendar: calendar,
            configuration: configuration
        )
        return week
    }

    /// The plan in time order, each item with the charge it starts with; a rest stays only before its step, still at its time.
    static func charged(
        _ plan: DayPlan,
        tasks: [TonyTask],
        day: DateInterval,
        energy: EnergyContext,
        calendar: Calendar,
        configuration: PlannerConfiguration
    ) -> DayPlan {
        var items = plan.items
        let final = dayForecast(items, tasks: tasks, day: day, energy: energy, calendar: calendar, configuration: configuration)
        items.sort { ($0.interval.start, $0.stepID.uuidString) < ($1.interval.start, $1.stepID.uuidString) }
        for index in items.indices {
            items[index].charge = final.charge(at: items[index].interval.start)
        }
        let rests = plan.rests.filter { rest in items.contains { $0.stepID == rest.beforeStepID && $0.interval.start == rest.interval.end } }
        return DayPlan(items: items, rests: rests, movedForEnergy: plan.movedForEnergy, leftToday: plan.leftToday)
    }

    /// The day's charge with its fixed load and the items given.
    private static func dayForecast(
        _ items: [DayPlan.Item],
        tasks: [TonyTask],
        day: DateInterval,
        energy: EnergyContext,
        calendar: Calendar,
        configuration: PlannerConfiguration
    ) -> EnergyForecast {
        EnergyModel.forecast(
            from: energy.morning,
            at: day.start,
            until: day.end,
            inputs: EnergyInputs(
                sleep: energy.sleep.filter { $0.interval.end > day.start && $0.interval.start < day.end },
                activities: energy.activities.filter { $0.interval.end > day.start && $0.interval.start < day.end }
                    + items.compactMap { activity(of: $0, in: tasks) }
            ),
            calendar: calendar,
            configuration: configuration.energy
        )
    }

    /// The tasks of the plan with an active step that a busy block now overlaps.
    public static func clashingTaskIDs(in plan: DayPlan, context: DayContext, tasks: [TonyTask]) -> Set<UUID> {
        let busy = context.blocks.filter { $0.availability == .busy }.map(\.interval)
        return Set(
            plan.items
                .filter { item in isActive(item, in: tasks) && busy.contains { $0.overlaps(item.interval) } }
                .map(\.taskID)
        )
    }

    /// Takes the tasks off the first day; they go first on the next day that keeps them, and the later days are planned again.
    public static func slideToTomorrow(
        _ taskIDs: [UUID],
        in week: WeekPlan,
        tasks: [TonyTask],
        completions: [Completion],
        days: [DayContext],
        energy: EnergyContext,
        calendar: Calendar,
        configuration: PlannerConfiguration
    ) -> WeekPlan {
        var week = week
        guard !week.days.isEmpty else { return week }
        var today = week.days[0].plan
        let leaving = Set(taskIDs)
        today.items.removeAll { leaving.contains($0.taskID) }
        today.rests.removeAll { rest in !today.items.contains { $0.stepID == rest.beforeStepID } }
        today.leftToday.removeAll { leaving.contains($0) }
        today.leftToday += taskIDs
        week.days[0].plan = today
        return planLaterDays(of: week, tasks: tasks, completions: completions, days: days, energy: energy, calendar: calendar, configuration: configuration)
    }

    /// The tasks that left the first day and are not back on it, in the order they left: they go first on the next days.
    static func carriedOver(from plan: DayPlan) -> [UUID] {
        let onPlan = Set(plan.items.map(\.taskID))
        var carried: [UUID] = []
        for taskID in plan.movedForEnergy + plan.leftToday where !onPlan.contains(taskID) && !carried.contains(taskID) {
            carried.append(taskID)
        }
        return carried
    }

    /// Plans the days after the first one again, from where the first day's plan leaves the charge, with its tasks counted as done
    /// and the tasks that left it first in line. The first day stays as it is.
    public static func planLaterDays(
        of week: WeekPlan,
        tasks: [TonyTask],
        completions: [Completion],
        days: [DayContext],
        energy: EnergyContext,
        calendar: Calendar,
        configuration: PlannerConfiguration
    ) -> WeekPlan {
        guard let first = week.days.first, let firstDay = days.first, days.count > 1 else { return week }
        let day = firstDay.interval
        let activities = energy.activities.filter { $0.interval.end > day.start && $0.interval.start < day.end }
            + first.plan.items.compactMap { activity(of: $0, in: tasks) }
        let endOfFirstDay = EnergyModel.forecast(
            from: energy.morning,
            at: day.start,
            until: day.end,
            inputs: EnergyInputs(sleep: energy.sleep.filter { $0.interval.end > day.start && $0.interval.start < day.end }, activities: activities),
            calendar: calendar,
            configuration: configuration.energy
        ).end
        var assumed = completions
        for taskID in Set(first.plan.items.map(\.taskID)) {
            if let end = first.plan.items.filter({ $0.taskID == taskID }).map(\.interval.end).max() {
                assumed.append(Completion(id: UUID(), taskID: taskID, date: end, outcome: .done))
            }
        }
        let laterDays = Array(days.dropFirst())
        var later = planWeek(
            tasks: tasks,
            completions: assumed,
            days: laterDays,
            now: laterDays[0].interval.start,
            energy: EnergyContext(morning: endOfFirstDay, sleep: energy.sleep, activities: energy.activities),
            calendar: calendar,
            configuration: configuration,
            carriedOver: carriedOver(from: first.plan).filter { taskID in tasks.first { $0.id == taskID }?.kind != .rest }
        ).days
        // Rests are proposed for today only.
        for index in later.indices {
            later[index].plan.rests = []
        }
        return WeekPlan(days: [first] + later)
    }

    /// Takes a task off the plan once it is done, all its steps at once.
    public static func removeDone(task taskID: UUID, from plan: DayPlan) -> DayPlan {
        var plan = plan
        let stepIDs = Set(plan.items.filter { $0.taskID == taskID }.map(\.stepID))
        plan.items.removeAll { $0.taskID == taskID }
        plan.rests.removeAll { stepIDs.contains($0.beforeStepID) }
        return plan
    }

    /// Takes a step off the plan once it is done: the timeline shows it where it was checked, from its completion.
    public static func removeDone(_ item: DayPlan.Item, from plan: DayPlan) -> DayPlan {
        var plan = plan
        plan.items.removeAll { $0.stepID == item.stepID }
        plan.rests.removeAll { $0.beforeStepID == item.stepID }
        return plan
    }

    /// Yesterday's planned tasks that were neither done nor refused, in the order of the plan.
    public static func unchecked(in saved: SavedPlan?, yesterday: Date, tasks: [TonyTask], completions: [Completion], calendar: Calendar) -> [TonyTask] {
        guard let saved, calendar.isDate(saved.day, inSameDayAs: yesterday), let plan = saved.week.days.first?.plan else { return [] }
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
        guard let plan = saved.week.days.first?.plan else { return [] }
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

    static func activity(of item: DayPlan.Item, in tasks: [TonyTask]) -> EnergyActivity? {
        guard let task = tasks.first(where: { $0.id == item.taskID }), let step = task.steps.first(where: { $0.id == item.stepID }) else { return nil }
        return EnergyActivity(kind: activityKind(of: step, in: task), interval: item.interval)
    }
}

extension Array {
    /// Nil when empty.
    var nonEmpty: Self? {
        isEmpty ? nil : self
    }
}
