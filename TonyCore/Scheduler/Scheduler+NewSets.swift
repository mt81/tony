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
        guard let placement = placed(set, of: task, notBefore: notBefore, board: &board) else {
            log("no set of \(task.name) yet: it is due after the days read, or needs more days")
            return
        }
        store(placement, as: placement.tasks, board: &board)
        log("new set of \(task.name) at \(time(placement.tasks[0].scheduledAt, in: board))")
    }

    private static func placeAgain(_ part: TakenOff, of task: TonyTask, from: Date, on board: inout Board) {
        guard let first = part.tasks.first else { return }
        let notBefore = notBeforeAgain(part, of: task, from: from, board: board)
        guard let placement = placed(part.tasks, of: task, notBefore: notBefore, board: &board) else {
            board.store(part.wholeSet)
            log("\(task.name) stays where it was: it is due after the days read, or needs more days")
            return
        }
        store(placement, as: part.wholeSet.map { old in placement.tasks.first { $0.id == old.id } ?? old }, board: &board)
        log("\(task.name) placed again from \(time(first.scheduledAt, in: board)) to \(time(placement.tasks[0].scheduledAt, in: board))")
    }

    /// The earliest the taken-off tasks may be placed again: after `from`, the waits of the tasks before them and what the set did.
    static func notBeforeAgain(_ part: TakenOff, of task: TonyTask, from: Date, board: Board) -> Date {
        guard let first = part.tasks.first else { return from }
        let waits = part.staying.prefix { $0.scheduledAt < first.scheduledAt }.map(\.nextStart)
        return ([from, board.input.now, task.notBefore, waits.max(), board.waitAfterDone(first.setID)] as [Date?]).compactMap { $0 }.max() ?? from
    }

    /// The set stored, then each set it pushed off its day placed from the next day, the best claim first.
    private static func store(_ placement: PlacedSet, as set: [SchedulerTask], board: inout Board) {
        board.store(set)
        for pushed in placement.pushed {
            placeAgain(pushed.part, of: pushed.task, from: pushed.from, on: &board)
        }
    }
}

extension TonyTask {
    /// The time a one-time task may start from.
    var notBefore: Date? {
        if case .onceBetween(let start, _) = schedule { start } else { nil }
    }
}
