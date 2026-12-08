import Foundation

/// What the user decided about today, read against today's completions and calendar.
struct Today {
    /// Pinned steps not done, not refused, not on a meeting, and not postponed past their time.
    let fixed: [DayPlan.Item]
    /// Tasks to place at the first free slot: added, or pinned steps that no longer hold, or due by their deadline.
    let toPlace: [Scheduler.Candidate]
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
            && Scheduler.postponedUntil(item.stepID, completions: todays, context: context).map({ item.interval.start >= $0 }) ?? true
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
                Scheduler.Candidate(task: task, remainingSteps: task.steps.filter { !isDone(taskID, step: $0.id) }, score: 0, hasDeadline: task.mustHappenBy != nil)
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
struct Ahead {
    /// The steps the user put on the day that still hold.
    let fixed: [DayPlan.Item]
    /// Tasks the user put on the day whose steps no longer hold, as on a meeting added since: placed again that day.
    let toPlace: [Scheduler.Candidate]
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
            Scheduler.Candidate(task: task, remainingSteps: task.steps, score: 0, hasDeadline: task.mustHappenBy != nil)
        }
        refused = saved.refused
        left = Set(pins.map(\.taskID) + saved.refused + saved.movedOff)
    }

    /// Whether the task is not one of the day's due tasks: the user put it there, refused it, or moved it off.
    func leaves(_ taskID: UUID) -> Bool {
        left.contains(taskID)
    }
}
