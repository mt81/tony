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
        let context = input.days[index]
        let energy = DayEnergy(index, input: input, start: state.start)
        let decisions = index == 0 ? input.today : nil
        let todays = index == 0 ? input.completions.filter { input.calendar.isDate($0.date, inSameDayAs: context.interval.start) } : []
        let today = decisions.map { Today($0, todays: todays, context: context, input: input) }
        let ahead = today == nil ? Ahead(context: context, input: input) : nil
        for taskID in ahead?.refused ?? [] {
            if let task = input.tasks.first(where: { $0.id == taskID }) {
                _ = state.slide(task, after: index, input: input)
            }
        }

        var items = today?.fixed ?? ahead?.fixed ?? []
        var movedForEnergy: [UUID] = []
        let toPlace = today?.toPlace
            ?? (ahead?.toPlace ?? []) + candidates(index, context: context, from: energy.from, input: input, state: state).filter { ahead?.leaves($0.task.id) != true }
        for candidate in toPlace {
            func placed(_ candidate: Candidate) -> [DayPlan.Item] {
                place(
                    candidate,
                    completions: todays.filter { $0.taskID == candidate.task.id },
                    context: context,
                    remainingContext: context.remaining(from: energy.from),
                    occupied: items.map(\.interval),
                    now: energy.from,
                    forecast: energy.forecast(with: items),
                    configuration: input.configuration.energy
                )
            }
            // A task the user added or put on this day goes in the first free slot when none fits its windows.
            let isAdded = decisions?.added.contains(candidate.task.id) == true || ahead?.toPlace.contains { $0.task.id == candidate.task.id } == true
            let placedSteps = placed(candidate).nonEmpty ?? (isAdded ? placed(candidate.inAnyWindow) : [])
            guard !placedSteps.isEmpty else { continue }
            if today == nil, !isAdded, !energy.isWithinBudget(energy.forecast(with: items + placedSteps)) {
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

        // The day mode leaves tasks out; what the user added and naps stay.
        let stays = Set((decisions?.added ?? []) + input.tasks.filter { $0.kind == .rest }.map(\.id))
        let leaving = decisions?.mode.map { modeLeaves($0, items: items, stays: stays, input: input) } ?? []
        let dayItems = items.filter { !leaving.contains($0.taskID) }
        if let today {
            // What left today goes first on the next day that keeps it.
            let onToday = Set(dayItems.map(\.taskID))
            for task in today.left(beyond: onToday) {
                _ = state.slide(task, after: 0, input: input)
            }
        }
        let day = finish(
            index,
            items: dayItems,
            movedForEnergy: decisions?.movedForEnergy ?? movedForEnergy,
            dismissedRests: decisions?.dismissedRests ?? [],
            energy: energy,
            input: input,
            state: &state
        )
        return (day, items + (today?.done ?? []))
    }

    /// Each task planned in `items`, counted done at its last step's end, so the later days see its cadence move on.
    static func plannedAsDone(_ items: [DayPlan.Item]) -> [Completion] {
        Dictionary(grouping: items, by: \.taskID).compactMap { taskID, steps in
            steps.map(\.interval.end).max().map { Completion(id: UUID(), taskID: taskID, date: $0, outcome: .done) }
        }
    }

    /// The due tasks of a day not planned afresh by the user: tasks slid here first, in the order they slid, then the ones
    /// with a deadline, then the rest by score. A nap joins a day only when the user adds it.
    private static func candidates(_ index: Int, context: DayContext, from: Date, input: PlanInput, state: WeekState) -> [Candidate] {
        let candidates = Planner.candidates(
            tasks: input.tasks.filter { $0.kind != .rest },
            completions: state.completions,
            context: context.remaining(from: from),
            now: from,
            calendar: input.calendar,
            configuration: input.configuration
        )
        .filter { state.movedTo[$0.task.id].map { $0 <= index } ?? true }
        let slidHere = state.slidOrder.compactMap { taskID in candidates.first { $0.task.id == taskID && state.movedTo[taskID] == index } }
        let others = candidates.filter { state.movedTo[$0.task.id] != index }
        return slidHere + others.filter(\.hasDeadline) + others.filter { !$0.hasDeadline }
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
                input.tasks.first { $0.id == completion.taskID }?.steps.first { $0.id == completion.stepID }?.duration
            }
            .reduce(0, +)
        func plannedTime(_ taskID: UUID) -> TimeInterval {
            items.filter { $0.taskID == taskID }.reduce(0) { $0 + $1.interval.duration }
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
            if hasDeadline(taskID) || (leaving.isEmpty && used + plannedTime(taskID) <= freeTime / 2) {
                used += plannedTime(taskID)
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
        state.completions += plannedAsDone(items)
        state.start = forecast.end
        let rests = rest.map { [$0] }?.filter { !dismissedRests.contains($0.beforeStepID) } ?? []
        return WeekPlan.Day(date: energy.interval.start, plan: DayPlan(items: items, rests: rests, movedForEnergy: movedForEnergy))
    }

}

/// What the user decided about today, read against today's completions and calendar.
private struct Today {
    /// Pinned steps not done, not refused, not on a meeting, and not postponed past their time.
    let fixed: [DayPlan.Item]
    /// Tasks to place at the first free slot: added, or pinned steps that no longer hold, or due by their deadline.
    let toPlace: [Planner.Candidate]
    /// Pinned steps done today, kept so that an unchecked step goes back to its time.
    let done: [DayPlan.Item]
    private let saved: SavedPlan
    private let tasks: [TonyTask]
    private let isDone: (UUID) -> Bool

    init(_ saved: SavedPlan, todays: [Completion], context: DayContext, input: PlanInput) {
        let refused = Set(todays.filter { $0.outcome == .notToday }.map(\.taskID))
        let busy = context.blocks.filter { $0.availability == .busy }.map(\.interval)
        func isDone(_ taskID: UUID, step stepID: UUID? = nil) -> Bool {
            todays.contains { $0.outcome == .done && $0.taskID == taskID && ($0.stepID == nil || (stepID != nil && $0.stepID == stepID)) }
        }
        let kept = saved.pinned.filter { item in input.tasks.contains { $0.id == item.taskID } && !refused.contains(item.taskID) }
        let open = kept.filter { !isDone($0.taskID, step: $0.stepID) }
        // A step unchecked after its time went to another task is placed again; the earlier pin keeps the time.
        var held: [DayPlan.Item] = []
        for item in open
        where !busy.contains(where: { $0.overlaps(item.interval) })
            && Planner.postponedUntil(item.stepID, completions: todays, context: context).map({ item.interval.start >= $0 }) ?? true
            && !held.contains(where: { $0.taskID != item.taskID && $0.interval.overlaps(item.interval) }) {
            held.append(item)
        }
        func holds(_ item: DayPlan.Item) -> Bool {
            held.contains(item)
        }
        let deadlines = input.tasks.filter { task in
            task.mustHappenBy.map { input.calendar.startOfDay(for: $0) <= context.interval.start } == true
                && task.isDue(completions: input.completions, on: context.interval.start, calendar: input.calendar)
        }
        var toPlace: [UUID] = []
        for taskID in saved.added + open.filter({ !holds($0) }).map(\.taskID) + deadlines.map(\.id)
        where !toPlace.contains(taskID) && !isDone(taskID) && !refused.contains(taskID) {
            // A task whose open steps are pinned and still hold keeps them.
            let pins = open.filter { $0.taskID == taskID }
            if pins.isEmpty || !pins.allSatisfy(holds) {
                toPlace.append(taskID)
            }
        }
        fixed = open.filter { !toPlace.contains($0.taskID) }
        done = kept.filter { isDone($0.taskID, step: $0.stepID) }
        self.toPlace = toPlace.compactMap { taskID in
            input.tasks.first { $0.id == taskID }.map { task in
                Planner.Candidate(task: task, remainingSteps: task.steps.filter { !isDone(taskID, step: $0.id) }, score: 0, hasDeadline: task.mustHappenBy != nil)
            }
        }
        self.saved = saved
        tasks = input.tasks
        self.isDone = { isDone($0) }
    }

    /// The tasks that were on today or did not fit its energy, are not on it now and are not done, in that order.
    func left(beyond onToday: Set<UUID>) -> [TonyTask] {
        var left: [UUID] = []
        for taskID in saved.pinned.map(\.taskID) + saved.movedForEnergy where !left.contains(taskID) && !onToday.contains(taskID) && !isDone(taskID) {
            left.append(taskID)
        }
        return left.compactMap { taskID in tasks.first { $0.id == taskID && $0.kind != .rest } }
    }
}

/// What the user did to a day that is planned afresh: a later day, or today before it is planned.
private struct Ahead {
    /// The steps the user put on the day that still hold.
    let fixed: [DayPlan.Item]
    /// Tasks the user put on the day whose steps no longer hold, as on a meeting added since: placed again that day.
    let toPlace: [Planner.Candidate]
    /// Not that day.
    let refused: [UUID]
    private let left: Set<UUID>

    /// Nil when the user did nothing to the day.
    init?(context: DayContext, input: PlanInput) {
        guard let saved = input.laterDays.first(where: { input.calendar.isDate($0.day, inSameDayAs: context.interval.start) }) else { return nil }
        let busy = context.blocks.filter { $0.availability == .busy }.map(\.interval)
        // A task done since the user put it here leaves; finishing one of its steps doesn't.
        let pins = saved.pinned.filter { item in
            input.tasks.contains { $0.id == item.taskID }
                && !input.completions.contains { $0.taskID == item.taskID && $0.stepID == nil && $0.outcome == .done && $0.date >= saved.changedAt }
        }
        func holds(_ item: DayPlan.Item) -> Bool {
            !busy.contains { $0.overlaps(item.interval) }
        }
        let unheld = Set(pins.filter { !holds($0) }.map(\.taskID))
        fixed = pins.filter { !unheld.contains($0.taskID) }
        toPlace = input.tasks.filter { unheld.contains($0.id) }.map { task in
            Planner.Candidate(task: task, remainingSteps: task.steps, score: 0, hasDeadline: task.mustHappenBy != nil)
        }
        refused = saved.refused
        left = Set(pins.map(\.taskID) + saved.refused + saved.movedOff)
    }

    /// Whether the task is not one of the day's due tasks: the user put it there, refused it, or moved it off.
    func leaves(_ taskID: UUID) -> Bool {
        left.contains(taskID)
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
