import Foundation

/// Why a task is or is not on a day, as the planner sees it: for the Debug tools.
public enum TaskCheck: Sendable, Hashable {
    case planned(Date)
    case doneToday
    case refusedToday
    case notDue
    /// A step fits no block of the day: its place, window or weather.
    case noBlock
    /// No free time left where its steps fit.
    case noRoom
    /// Placed alone at `start`, the day would stay within the budget.
    case fits(start: Date, lowest: Double?, atBedtime: Double?)
    /// Placed alone at `start`, the charge would go under the floor, or under the floor plus the reserve at bedtime.
    case overBudget(start: Date, lowest: Double?, atBedtime: Double?)
}

extension Planner {
    /// Each task against the day as planned: where it is, or why it is not there. The day starts from `start`.
    public static func check(
        tasks: [TonyTask],
        completions: [Completion],
        plan: DayPlan,
        context: DayContext,
        from: Date,
        start: EnergyState,
        energy: EnergyContext,
        calendar: Calendar,
        configuration: PlannerConfiguration
    ) -> [(task: TonyTask, check: TaskCheck)] {
        let day = context.interval
        let sleep = energy.sleep.filter { $0.interval.end > day.start && $0.interval.start < day.end }
        let bedtime = sleep.map(\.interval.start).filter { $0 > from && $0 < day.end }.min() ?? day.end
        let fixedLoad = energy.activities.filter { $0.interval.end > day.start && $0.interval.start < day.end }
        func forecast(_ items: [DayPlan.Item]) -> EnergyForecast {
            EnergyModel.forecast(
                from: start,
                at: day.start,
                until: day.end,
                inputs: EnergyInputs(sleep: sleep, activities: fixedLoad + items.compactMap { activity(of: $0, in: tasks) }),
                calendar: calendar,
                configuration: configuration.energy
            )
        }
        let withPlan = forecast(plan.items)
        let occupied = plan.items.filter { isActive($0, in: tasks) }.map(\.interval)
        let todays = completions.filter { calendar.isDate($0.date, inSameDayAs: day.start) }

        return tasks.filter { $0.kind != .rest }.map { task in
            if let first = plan.items.first(where: { $0.taskID == task.id }) {
                return (task, .planned(first.interval.start))
            }
            if todays.contains(where: { $0.taskID == task.id && $0.stepID == nil && $0.outcome == .done }) {
                return (task, .doneToday)
            }
            if todays.contains(where: { $0.taskID == task.id && $0.outcome == .notToday }) {
                return (task, .refusedToday)
            }
            guard task.isDue(completions: completions, on: day.start, calendar: calendar) else {
                return (task, .notDue)
            }
            guard task.steps.allSatisfy({ step in context.blocks.contains { fits(step, of: task, in: $0, conditions: context.conditions) } }) else {
                return (task, .noBlock)
            }
            let candidate = Candidate(task: task, remainingSteps: task.steps, score: 0, hasDeadline: task.mustHappenBy != nil)
            let placed = placeAtTheirSpeed(
                candidate,
                completions: [],
                context: context,
                remainingContext: context.remaining(from: from),
                occupied: occupied,
                now: from,
                forecast: withPlan,
                configuration: configuration.energy
            )
            guard let first = placed.first else {
                return (task, .noRoom)
            }
            let trial = forecast(plan.items + placed)
            let lowest = trial.lowestCharge(in: DateInterval(start: from, end: max(from, bedtime)))
            let atBedtime = trial.charge(at: bedtime.addingTimeInterval(-60))
            let isWithin = (lowest ?? 100) >= configuration.energy.floor
                && (atBedtime ?? 100) >= configuration.energy.floor + configuration.energy.eveningReserve
            return (task, isWithin ? .fits(start: first.interval.start, lowest: lowest, atBedtime: atBedtime) : .overBudget(start: first.interval.start, lowest: lowest, atBedtime: atBedtime))
        }
    }
}
