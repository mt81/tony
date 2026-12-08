import Foundation

extension Scheduler {
    /// Every task with no undone set gets one when it comes due: a repeating task from its due day, a one-time task when
    /// nothing of it is in the log. Deadlines first, then by score, so the best claim on the time comes first.
    static func placeNewSets(_ board: inout Board) {
        let input = board.input
        let withSet = Set(board.sets.tasks.map(\.taskID))
        let due = input.tasks.filter { !withSet.contains($0.id) && $0.dueDay(history: board.history, calendar: input.calendar) != nil }
        for task in inOrder(due, input: input, history: board.history) {
            placeNewSet(of: task, on: &board)
        }
    }

    private static func placeNewSet(of task: TonyTask, on board: inout Board) {
        let input = board.input
        guard
            let head = task.schedulerSet(setID: UUID(), scheduledAt: input.now),
            let dueDay = task.dueDay(history: board.history, calendar: input.calendar)
        else { return }
        let set = head.chain.map(\.alone)

        if case .onceAt(let date) = task.schedule {
            board.store(stacked(set, from: date))
            log("new set of \(task.name) at \(time(date, in: board)): it is at a set time")
            return
        }
        let notBefore = max(input.now, dueDay, task.notBefore ?? .distantPast)
        let lastDay = task.mustHappenBy.map { lastDayIndex(by: $0, board: board) }
        guard let dueIndex = input.days.firstIndex(where: { $0.interval.end > notBefore }) else {
            log("no set of \(task.name) yet: it is due after the days searched")
            return
        }
        let placed = placeOnFirstDay(set, notBefore: notBefore, through: lastDay, strictness: .strict, board: &board)
            ?? placedWhereNothingFits(set, dueIndex: dueIndex, lastDay: lastDay, notBefore: notBefore, board: &board)
        board.store(placed)
        log("new set of \(task.name) at \(time(placed[0].scheduledAt, in: board))")
    }

    /// With an end date: on the last day, over the budget if it must. Without: on the due day, whatever it needs.
    private static func placedWhereNothingFits(
        _ set: [SchedulerTask],
        dueIndex: Int,
        lastDay: Int?,
        notBefore: Date,
        board: inout Board
    ) -> [SchedulerTask] {
        let index = max(lastDay ?? dueIndex, dueIndex)
        let strictness: [Strictness] = lastDay == nil ? [.anywhere] : [.overBudget, .anywhere]
        for strictness in strictness {
            if let placed = place(set, on: index, notBefore: notBefore, strictness: strictness, board: &board) {
                log("\(set[0].name) fits no day: placed on day \(index) with \(strictness)")
                return placed
            }
        }
        log("\(set[0].name) fits no day, nor free time on day \(index): stacked from the start of it")
        return stacked(set, from: max(notBefore, board.input.days[index].interval.start))
    }

    /// The day an end date falls on; today when it is past, the last day searched when it is after them.
    private static func lastDayIndex(by end: Date, board: Board) -> Int {
        board.dayIndex(of: end) ?? (end < board.input.now ? 0 : board.input.days.count - 1)
    }
}

extension TonyTask {
    /// The time a one-time task may start from.
    var notBefore: Date? {
        if case .onceBetween(let start, _) = schedule { start } else { nil }
    }
}
