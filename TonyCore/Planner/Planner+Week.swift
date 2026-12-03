import Foundation
import MemberwiseInit

/// Everything a plan is made from.
@MemberwiseInit(.public)
public struct PlanInput: Sendable {
    public var tasks: [TonyTask]
    public var completions: [Completion]
    /// Today first, then the days after it.
    public var days: [DayContext]
    public var now: Date
    public var energy: EnergyContext
    public var calendar: Calendar
    public var configuration: PlannerConfiguration
    /// What the user decided about today; nil plans today afresh.
    public var today: SavedPlan? = nil
    /// What the user did to the days after today, and to today while it is not planned yet.
    public var laterDays: [SavedPlan.LaterDay] = []
}

extension Planner {
    /// The one planning function. Days are planned in order, each from the charge the day before leaves.
    /// Today is planned afresh the first time, then rebuilt from what the user decided. The later days are always planned
    /// afresh around what the user did to them: tasks by score while the charge stays within the budget; a task that does
    /// not fit slides to the next day that keeps it and goes first there. A task with a deadline is never dropped.
    /// Returns the week, and today's steps where they stand, to keep.
    public static func plan(_ input: PlanInput) -> (week: WeekPlan, pinned: [DayPlan.Item]) {
        var state = WeekState(completions: input.completions, start: input.energy.morning)
        var days: [WeekPlan.Day] = []
        var pinned: [DayPlan.Item] = []
        for index in input.days.indices {
            let planned = planDay(index, input: input, state: &state)
            days.append(planned.day)
            if index == 0 {
                pinned = planned.pinned
            }
        }
        return (WeekPlan(days: days), pinned)
    }

    /// The week planned afresh.
    public static func planWeek(
        tasks: [TonyTask],
        completions: [Completion],
        days: [DayContext],
        now: Date,
        energy: EnergyContext,
        calendar: Calendar,
        configuration: PlannerConfiguration
    ) -> WeekPlan {
        plan(PlanInput(tasks: tasks, completions: completions, days: days, now: now, energy: energy, calendar: calendar, configuration: configuration)).week
    }

    /// One day planned on its own, as the first day of a week of one.
    public static func plan(
        tasks: [TonyTask],
        completions: [Completion],
        context: DayContext,
        now: Date,
        energy: EnergyContext,
        calendar: Calendar,
        configuration: PlannerConfiguration
    ) -> DayPlan {
        planWeek(tasks: tasks, completions: completions, days: [context], now: now, energy: energy, calendar: calendar, configuration: configuration)
            .days.first?.plan ?? DayPlan(items: [])
    }

    /// One day, the same way for every day. A day starts from its fixed steps, then places tasks one at a time: each stays
    /// if the charge stays within the budget, or slides to the next day that keeps it.
    /// Today, once the user has it, its pinned steps that still hold are fixed, only the tasks the user asked for are added
    /// (with no budget: the user asked), and the day mode leaves tasks out. The other days keep the steps the user put on
    /// them, place again those that no longer hold (with no budget either), and take the other due tasks by score.
    /// Returns the day, and its steps before the day mode, to keep.
    private static func planDay(_ index: Int, input: PlanInput, state: inout WeekState) -> (day: WeekPlan.Day, pinned: [DayPlan.Item]) {
        let draft = DayDraft(index, input: input, start: state.start)
        for taskID in draft.ahead?.refused ?? [] {
            if let task = input.tasks.first(where: { $0.id == taskID }) {
                _ = state.slide(task, after: index, input: input)
            }
        }

        var items = draft.today?.fixed ?? draft.ahead?.fixed ?? []
        var movedForEnergy: [UUID] = []
        for candidate in draft.toPlace(state: state) {
            let placedSteps = draft.placed(candidate, among: items)
            guard !placedSteps.isEmpty else { continue }
            if draft.today == nil, !draft.isAdded(candidate), !draft.energy.isWithinBudget(draft.energy.forecast(with: items + placedSteps)) {
                if state.slide(candidate.task, after: index, input: input) {
                    if index == 0 {
                        movedForEnergy.append(candidate.task.id)
                    }
                    continue
                }
                guard candidate.hasDeadline else { continue }
            }
            items += placedSteps
        }

        let leaving = draft.leaving(items)
        let dayItems = items.filter { !leaving.contains($0.taskID) }
        if let today = draft.today {
            // What left today goes first on the next day that keeps it.
            let onToday = Set(dayItems.map(\.taskID))
            for task in today.left(beyond: onToday) {
                _ = state.slide(task, after: 0, input: input)
            }
        }
        let day = finish(
            index,
            items: dayItems,
            movedForEnergy: draft.decisions?.movedForEnergy ?? movedForEnergy,
            dismissedRests: draft.decisions?.dismissedRests ?? [],
            energy: draft.energy,
            input: input,
            state: &state
        )
        return (day, items + (draft.today?.done ?? []))
    }

    /// Each task planned in `items`, counted done at its last step's end, so the later days see its cadence move on.
    static func plannedAsDone(_ items: [DayPlan.Item]) -> [Completion] {
        Dictionary(grouping: items, by: \.taskID).compactMap { taskID, steps in
            steps.map(\.interval.end).max().map { Completion(id: UUID(), taskID: taskID, date: $0, outcome: .done) }
        }
    }

    // MARK: Every day

    /// The day in time order with each step's charge, the rest proposed today, its tasks counted done for the next days,
    /// and the charge it leaves.
    private static func finish(
        _ index: Int,
        items: [DayPlan.Item],
        movedForEnergy: [UUID],
        dismissedRests: [UUID],
        energy: DayEnergy,
        input: PlanInput,
        state: inout WeekState
    ) -> WeekPlan.Day {
        var items = items.sorted { ($0.interval.start, $0.stepID.uuidString) < ($1.interval.start, $1.stepID.uuidString) }
        let forecast = energy.forecast(with: items)
        for itemIndex in items.indices {
            items[itemIndex].charge = forecast.charge(at: items[itemIndex].interval.start)
        }
        let rest = index == 0
            ? restProposal(
                items: items,
                tasks: input.tasks,
                context: input.days[index],
                from: energy.from,
                bedtime: energy.bedtime,
                final: forecast,
                forecast: { energy.forecast(adding: $0) },
                configuration: input.configuration.energy
            )
            : nil
        state.completions += plannedAsDone(items)
        state.start = forecast.end
        let rests = rest.map { [$0] }?.filter { !dismissedRests.contains($0.beforeStepID) } ?? []
        return WeekPlan.Day(date: energy.interval.start, plan: DayPlan(items: items, rests: rests, movedForEnergy: movedForEnergy))
    }
}
