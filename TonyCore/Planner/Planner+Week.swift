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
}

extension Planner {
    /// The one planning function. Days are planned in order, each from the charge the day before leaves.
    /// Today is planned afresh the first time, then rebuilt from what the user decided. The later days are always planned
    /// afresh: tasks by score while the charge stays within the budget; a task that does not fit slides to the next day that
    /// keeps it and goes first there. A task with a deadline is never dropped.
    /// Returns the week, and today's steps where they stand, to keep.
    public static func plan(_ input: PlanInput) -> (week: WeekPlan, pinned: [DayPlan.Item]) {
        var state = WeekState(completions: input.completions, start: input.energy.morning)
        var days: [WeekPlan.Day] = []
        var pinned: [DayPlan.Item] = []
        for index in input.days.indices {
            if index == 0, let today = input.today {
                let kept = keptToday(today, input: input, state: &state)
                days.append(kept.day)
                pinned = kept.pinned
            } else {
                days.append(planDay(index, input: input, state: &state))
                if index == 0 {
                    pinned = days[0].plan.items
                }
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

    // MARK: A day planned afresh

    private static func planDay(_ index: Int, input: PlanInput, state: inout WeekState) -> WeekPlan.Day {
        let context = input.days[index]
        let energy = DayEnergy(index, input: input, start: state.start)
        let candidates = Planner.candidates(
            // A nap joins a day only when the user adds it.
            tasks: input.tasks.filter { $0.kind != .rest },
            completions: state.completions,
            context: context.remaining(from: energy.from),
            now: energy.from,
            calendar: input.calendar,
            configuration: input.configuration
        )
        .filter { state.movedTo[$0.task.id].map { $0 <= index } ?? true }
        // Tasks slid here come first, in the order they slid, then the ones with a deadline, then the rest by score.
        let slidHere = state.slidOrder.compactMap { taskID in candidates.first { $0.task.id == taskID && state.movedTo[taskID] == index } }
        let others = candidates.filter { state.movedTo[$0.task.id] != index }
        let ordered = slidHere + others.filter(\.hasDeadline) + others.filter { !$0.hasDeadline }

        let todays = index == 0 ? state.completions.filter { input.calendar.isDate($0.date, inSameDayAs: energy.from) } : []
        var items: [DayPlan.Item] = []
        var movedForEnergy: [UUID] = []
        for candidate in ordered {
            let placed = placeAtTheirSpeed(
                candidate,
                completions: todays.filter { $0.taskID == candidate.task.id },
                context: context,
                remainingContext: context.remaining(from: energy.from),
                occupied: activeIntervals(items, tasks: input.tasks),
                now: energy.from,
                forecast: energy.forecast(with: items),
                configuration: input.configuration.energy
            )
            guard !placed.isEmpty else { continue }
            if !energy.isWithinBudget(energy.forecast(with: items + placed)) {
                if state.slide(candidate.task, after: index, input: input) {
                    if index == 0 {
                        movedForEnergy.append(candidate.task.id)
                    }
                    continue
                }
                guard candidate.hasDeadline else { continue }
            }
            items += placed
        }
        return finish(index, items: items, movedForEnergy: movedForEnergy, dismissedRests: [], energy: energy, input: input, state: &state)
    }

    // MARK: Today as the user left it

    /// Today's pinned steps that still hold, the tasks that need a place again (added, postponed, clashing with a meeting,
    /// or due by their deadline) at the first free slot, and the day mode's choice. What leaves today slides to the next days.
    private static func keptToday(_ saved: SavedPlan, input: PlanInput, state: inout WeekState) -> (day: WeekPlan.Day, pinned: [DayPlan.Item]) {
        let context = input.days[0]
        let energy = DayEnergy(0, input: input, start: state.start)
        let todays = input.completions.filter { input.calendar.isDate($0.date, inSameDayAs: context.interval.start) }
        let refused = Set(todays.filter { $0.outcome == .notToday }.map(\.taskID))
        let busy = context.blocks.filter { $0.availability == .busy }.map(\.interval)
        func isDone(_ taskID: UUID, step stepID: UUID? = nil) -> Bool {
            todays.contains { $0.outcome == .done && $0.taskID == taskID && ($0.stepID == nil || (stepID != nil && $0.stepID == stepID)) }
        }
        func task(_ taskID: UUID) -> TonyTask? {
            input.tasks.first { $0.id == taskID }
        }
        /// After Later, the step waits until the end of the block it was postponed in.
        func postponedUntil(_ item: DayPlan.Item) -> Date? {
            todays.last { $0.stepID == item.stepID && $0.outcome == .later }
                .flatMap { later in context.blocks.first { $0.interval.contains(later.date) } }
                .map(\.interval.end)
        }
        func holds(_ item: DayPlan.Item) -> Bool {
            !(isActive(item, in: input.tasks) && busy.contains { $0.overlaps(item.interval) })
                && postponedUntil(item).map { item.interval.start >= $0 } ?? true
        }
        let open = saved.pinned.filter { task($0.taskID) != nil && !isDone($0.taskID, step: $0.stepID) && !refused.contains($0.taskID) }

        var toPlace: [UUID] = []
        let deadlines = input.tasks.filter { task in
            task.mustHappenBy.map { input.calendar.startOfDay(for: $0) <= context.interval.start } == true
                && task.isDue(completions: input.completions, on: context.interval.start, calendar: input.calendar)
        }
        for taskID in saved.added + open.filter { !holds($0) }.map(\.taskID) + deadlines.map(\.id)
        where !toPlace.contains(taskID) && !isDone(taskID) && !refused.contains(taskID) {
            toPlace.append(taskID)
        }
        // A task whose open steps are pinned and still hold keeps them.
        toPlace.removeAll { taskID in open.contains { $0.taskID == taskID } && open.filter { $0.taskID == taskID }.allSatisfy(holds) }

        var items = open.filter { !toPlace.contains($0.taskID) }
        for taskID in toPlace {
            guard let task = task(taskID) else { continue }
            let candidate = Candidate(task: task, remainingSteps: task.steps.filter { !isDone(taskID, step: $0.id) }, score: 0, hasDeadline: task.mustHappenBy != nil)
            func placed(_ candidate: Candidate) -> [DayPlan.Item] {
                placeAtTheirSpeed(
                    candidate,
                    completions: todays.filter { $0.taskID == taskID },
                    context: context,
                    remainingContext: context.remaining(from: energy.from),
                    occupied: activeIntervals(items, tasks: input.tasks),
                    now: energy.from,
                    forecast: energy.forecast(with: items),
                    configuration: input.configuration.energy
                )
            }
            // A task the user added goes in the first free slot when none fits its windows.
            items += placed(candidate).nonEmpty ?? (saved.added.contains(taskID) ? placed(candidate.inAnyWindow) : [])
        }

        // The day mode leaves tasks out; what the user added and naps stay.
        let stays = Set(saved.added + input.tasks.filter { $0.kind == .rest }.map(\.id))
        let leaving = saved.mode.map { modeLeaves($0, items: items, stays: stays, input: input) } ?? []
        let today = items.filter { !leaving.contains($0.taskID) }

        // What left today goes first on the next day that keeps it.
        let onToday = Set(today.map(\.taskID))
        var left: [UUID] = []
        for taskID in saved.pinned.map(\.taskID) + saved.movedForEnergy where !left.contains(taskID) && !onToday.contains(taskID) && !isDone(taskID) {
            left.append(taskID)
        }
        for taskID in left {
            if let task = task(taskID), task.kind != .rest {
                _ = state.slide(task, after: 0, input: input)
            }
        }

        let day = finish(0, items: today, movedForEnergy: saved.movedForEnergy, dismissedRests: saved.dismissedRests, energy: energy, input: input, state: &state)
        return (day, items)
    }

    /// The tasks a day mode takes off today. Skip today keeps only the tasks with a deadline. Keep today lighter keeps tasks
    /// by score, those with a deadline first, while their active time and what was done today fit in half of the day's
    /// free time between waking and bedtime; from the first that does not, the rest leave.
    private static func modeLeaves(_ mode: DayMode, items: [DayPlan.Item], stays: Set<UUID>, input: PlanInput) -> Set<UUID> {
        var taskIDs: [UUID] = []
        for item in items where !taskIDs.contains(item.taskID) && !stays.contains(item.taskID) {
            taskIDs.append(item.taskID)
        }
        func hasDeadline(_ taskID: UUID) -> Bool {
            input.tasks.first { $0.id == taskID }?.mustHappenBy != nil
        }
        guard mode == .lighter, let context = input.days.first else {
            return Set(taskIDs.filter { !hasDeadline($0) })
        }

        let freeTime = context.blocks.filter { $0.availability == .free && $0.window != .night }.reduce(0) { $0 + $1.interval.duration }
        let doneTime = input.completions
            .filter { $0.outcome == .done && input.calendar.isDate($0.date, inSameDayAs: context.interval.start) }
            .compactMap { completion -> TimeInterval? in
                let step = input.tasks.first { $0.id == completion.taskID }?.steps.first { $0.id == completion.stepID }
                return step?.mode == .active ? step?.duration : nil
            }
            .reduce(0, +)
        func activeTime(_ taskID: UUID) -> TimeInterval {
            items.filter { $0.taskID == taskID && isActive($0, in: input.tasks) }.reduce(0) { $0 + $1.interval.duration }
        }
        let ranked = candidates(
            tasks: input.tasks.filter { taskIDs.contains($0.id) },
            completions: input.completions,
            context: context,
            now: context.interval.start,
            calendar: input.calendar,
            configuration: input.configuration
        ).map(\.task.id)
        let byScore = ranked + taskIDs.filter { !ranked.contains($0) }

        var used = doneTime
        var leaving: Set<UUID> = []
        for taskID in byScore.filter(hasDeadline) + byScore.filter({ !hasDeadline($0) }) {
            if hasDeadline(taskID) || (leaving.isEmpty && used + activeTime(taskID) <= freeTime / 2) {
                used += activeTime(taskID)
            } else {
                leaving.insert(taskID)
            }
        }
        return leaving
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
        for taskID in Set(items.map(\.taskID)) {
            if let end = items.filter({ $0.taskID == taskID }).map(\.interval.end).max() {
                state.completions.append(Completion(id: UUID(), taskID: taskID, date: end, outcome: .done))
            }
        }
        state.start = forecast.end
        let rests = rest.map { [$0] }?.filter { !dismissedRests.contains($0.beforeStepID) } ?? []
        return WeekPlan.Day(date: energy.interval.start, plan: DayPlan(items: items, rests: rests, movedForEnergy: movedForEnergy))
    }

    static func isActive(_ item: DayPlan.Item, in tasks: [TonyTask]) -> Bool {
        tasks.first { $0.id == item.taskID }?.steps.first { $0.id == item.stepID }?.mode == .active
    }

    private static func activeIntervals(_ items: [DayPlan.Item], tasks: [TonyTask]) -> [DateInterval] {
        items.filter { isActive($0, in: tasks) }.map(\.interval)
    }
}

/// What the days planned so far leave to the next.
private struct WeekState {
    /// The completions, with the tasks planned on earlier days counted as done there, so their cadence moves on.
    var completions: [Completion]
    /// The charge at the start of the day being planned.
    var start: EnergyState
    /// Tasks slid to a later day, by the day's index, in the order they slid.
    var movedTo: [UUID: Int] = [:]
    var slidOrder: [UUID] = []

    /// Slides the task to the next day after `index` that keeps it, first in line there; false when there is none.
    mutating func slide(_ task: TonyTask, after index: Int, input: PlanInput) -> Bool {
        guard let later = Planner.nextLaterDay(for: task, after: index, days: input.days, completions: completions, calendar: input.calendar) else {
            return false
        }
        movedTo[task.id] = later
        slidOrder.removeAll { $0 == task.id }
        slidOrder.append(task.id)
        return true
    }
}

/// One day's charge: its nights and fixed load, from the charge it starts with, and the budget it is checked against.
private struct DayEnergy {
    let interval: DateInterval
    /// Now, today; the start of the day, later.
    let from: Date
    let bedtime: Date
    let sleep: [SleepPeriod]
    let fixedLoad: [EnergyActivity]
    let start: EnergyState
    let input: PlanInput

    init(_ index: Int, input: PlanInput, start: EnergyState) {
        let interval = input.days[index].interval
        let from = index == 0 ? min(max(input.now, interval.start), interval.end) : interval.start
        let sleep = input.energy.sleep.filter { $0.interval.end > interval.start && $0.interval.start < interval.end }
        self.interval = interval
        self.from = from
        self.sleep = sleep
        bedtime = sleep.map(\.interval.start).filter { $0 > from && $0 < interval.end }.min() ?? interval.end
        fixedLoad = input.energy.activities.filter { $0.interval.end > interval.start && $0.interval.start < interval.end }
        self.start = start
        self.input = input
    }

    /// The day with its fixed load and the activities given.
    func forecast(adding activities: [EnergyActivity]) -> EnergyForecast {
        EnergyModel.forecast(
            from: start,
            at: interval.start,
            until: interval.end,
            inputs: EnergyInputs(sleep: sleep, activities: fixedLoad + activities),
            calendar: input.calendar,
            configuration: input.configuration.energy
        )
    }

    /// The day with its fixed load and the steps given.
    func forecast(with items: [DayPlan.Item]) -> EnergyForecast {
        forecast(adding: items.compactMap { Planner.activity(of: $0, in: input.tasks) })
    }

    /// The charge stays above the minimum until bedtime, and above the bedtime minimum then.
    func isWithinBudget(_ forecast: EnergyForecast) -> Bool {
        let lowest = forecast.lowestCharge(in: DateInterval(start: from, end: max(from, bedtime))) ?? 100
        let atBedtime = forecast.charge(at: bedtime.addingTimeInterval(-60)) ?? 100
        return lowest >= input.configuration.energy.minimumChargePercent && atBedtime >= input.configuration.energy.minimumBedtimeChargePercent
    }
}

extension Planner.Candidate {
    /// The same task with no window on it or its steps.
    var inAnyWindow: Self {
        var candidate = self
        candidate.task.requirements.windows = []
        for index in candidate.task.steps.indices {
            candidate.task.steps[index].requirements.windows = []
        }
        for index in candidate.remainingSteps.indices {
            candidate.remainingSteps[index].requirements.windows = []
        }
        return candidate
    }
}

extension Array {
    /// Nil when empty.
    var nonEmpty: Self? {
        isEmpty ? nil : self
    }
}

extension DateInterval {
    /// Whether the two share some time; touching ends do not count.
    func overlaps(_ other: DateInterval) -> Bool {
        start < other.end && other.start < end
    }
}
