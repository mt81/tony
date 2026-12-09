import Foundation

extension Scheduler {
    /// Every task with no undone set gets one when it comes due: a repeating task from its due day, a one-time task when
    /// nothing of it is in the log. The movable tasks a replan took off are placed again in the same pass, each in its
    /// set. Deadlines first, then by score, so the best claim on the time comes first.
    static func placeSets(_ board: inout Board, replanningFrom replan: Replan?) {
        let input = board.input
        let withSet = Set(board.sets.tasks.map(\.taskID))
        let takenOff = replan.map { takeOff(from: $0, board: &board) } ?? [:]
        let due = input.tasks.filter { !withSet.contains($0.id) && $0.dueDay(history: board.history, calendar: input.calendar) != nil }
        let again = input.tasks.filter { takenOff[$0.id] != nil }
        for task in inOrder(due + again, input: input, history: board.history) {
            if let part = takenOff[task.id], let replan {
                placeAgain(part, of: task, from: replan.from, on: &board)
            } else {
                placeNewSet(of: task, on: &board)
            }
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
        guard let placed = placed(set, of: task, notBefore: notBefore, board: &board) else {
            log("no set of \(task.name) yet: it is due after the days searched")
            return
        }
        board.store(placed)
        log("new set of \(task.name) at \(time(placed[0].scheduledAt, in: board))")
    }

    private static func placeAgain(_ part: TakenOff, of task: TonyTask, from: Date, on board: inout Board) {
        guard let first = part.tasks.first else { return }
        let waits = part.staying.prefix { $0.scheduledAt < first.scheduledAt }.map(\.nextStart)
        let notBefore = ([from, board.input.now, task.notBefore, waits.max(), board.waitAfterDone(first.setID)] as [Date?]).compactMap { $0 }.max() ?? from
        guard let placed = placed(part.tasks, of: task, notBefore: notBefore, board: &board) else {
            board.store(part.wholeSet)
            log("\(task.name) stays where it was: it is due after the days searched")
            return
        }
        board.store(part.wholeSet.map { old in placed.first { $0.id == old.id } ?? old })
        log("\(task.name) placed again from \(time(first.scheduledAt, in: board)) to \(time(placed[0].scheduledAt, in: board))")
    }

    /// The tasks on the first day that fits them by their end date, else where nothing fits. Nil when `notBefore` is after the days searched.
    private static func placed(_ set: [SchedulerTask], of task: TonyTask, notBefore: Date, board: inout Board) -> [SchedulerTask]? {
        let lastDay = task.mustHappenBy.map { lastDayIndex(by: $0, board: board) }
        guard let dueIndex = board.input.days.firstIndex(where: { $0.interval.end > notBefore }) else { return nil }
        return placeOnFirstDay(set, notBefore: notBefore, through: lastDay, strictness: .strict, board: &board)
            ?? placedWhereNothingFits(set, dueIndex: dueIndex, lastDay: lastDay, notBefore: notBefore, board: &board)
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
