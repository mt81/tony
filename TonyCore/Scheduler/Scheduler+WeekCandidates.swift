import Foundation

extension Scheduler {
    /// The due tasks of a day not planned afresh by the user: tasks slid here first, in the order they slid, then the ones
    /// with a deadline, then the rest by score. A nap joins a day only when the user adds it.
    static func candidates(_ index: Int, context: DayContext, from: Date, input: PlanInput, state: WeekState) -> [Candidate] {
        let candidates = Scheduler.candidates(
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
    static func modeLeaves(_ mode: DayMode, items: [DayPlan.Item], stays: Set<UUID>, input: PlanInput) -> Set<UUID> {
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
        func plannedTime(_ taskID: UUID) -> TimeInterval {
            items.filter { $0.taskID == taskID }.reduce(0) { $0 + $1.interval.duration }
        }
        let byScore = rankedByScore(taskIDs, context: context, input: input)

        var used = doneTime(on: context, input: input)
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

    private static func doneTime(on context: DayContext, input: PlanInput) -> TimeInterval {
        input.completions
            .filter { $0.outcome == .done && input.calendar.isDate($0.date, inSameDayAs: context.interval.start) }
            .compactMap { completion -> TimeInterval? in
                input.tasks.first { $0.id == completion.taskID }?.steps.first { $0.id == completion.stepID }?.duration
            }
            .reduce(0, +)
    }

    /// The tasks the scheduler scores, by score, then the others.
    private static func rankedByScore(_ taskIDs: [UUID], context: DayContext, input: PlanInput) -> [UUID] {
        let ranked = candidates(
            tasks: input.tasks.filter { taskIDs.contains($0.id) },
            completions: input.completions,
            context: context,
            now: context.interval.start,
            calendar: input.calendar,
            configuration: input.configuration
        ).map(\.task.id)
        return ranked + taskIDs.filter { !ranked.contains($0) }
    }
}
