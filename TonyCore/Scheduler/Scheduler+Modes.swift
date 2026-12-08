import Foundation

extension Scheduler {
    /// A day mode takes tasks off its day: the sets it leaves go to the next day that fits, and stay where they are when
    /// none does. Days run in order, so a set sent to a day with a mode is looked at again there. Turning a mode off
    /// brings nothing back.
    static func applyDayModes(_ board: inout Board) {
        let input = board.input
        for index in input.days.indices {
            guard let mode = input.modes[input.days[index].interval.start] else { continue }
            for setID in modeLeaves(mode, on: index, board: board) {
                send(setID, awayFrom: index, mode: mode, board: &board)
            }
        }
    }

    /// The sets a mode takes off the day. Skip keeps the tasks with an end date. Keep lighter keeps tasks by score, those
    /// with an end date first, while their time and what was done that day fit in half of the day's free time between waking
    /// and bedtime; from the first that does not, the rest leave.
    static func modeLeaves(_ mode: DayMode, on index: Int, board: Board) -> [UUID] {
        let input = board.input
        let day = input.days[index]
        let movable = board.sets.setIDs.filter { setID in
            board.sets[setID].contains { $0.isMovable(at: input.now) && day.interval.holds($0.scheduledAt) }
        }
        let tasks = Dictionary(input.tasks.map { ($0.id, $0) }) { first, _ in first }
        func task(of setID: UUID) -> TonyTask? {
            board.sets[setID].first.flatMap { tasks[$0.taskID] }
        }
        func hasEndDate(_ setID: UUID) -> Bool {
            task(of: setID)?.mustHappenBy != nil
        }
        guard mode == .lighter else {
            return movable.filter { !hasEndDate($0) }
        }

        let freeTime = day.blocks.filter { $0.availability == .free && $0.window != .night }.reduce(0) { $0 + $1.interval.duration }
        func time(of setID: UUID) -> TimeInterval {
            board.sets[setID].filter { $0.interval.overlaps(day.interval) }.reduce(0) { $0 + $1.duration }
        }
        let stuck = board.sets.tasks.filter { $0.interval.overlaps(day.interval) && !$0.isMovable(at: input.now) }
        var used = doneTime(on: day, log: input.log) + stuck.reduce(0) { $0 + $1.duration }
        let byScore = inOrder(movable.compactMap(task(of:)), input: input, history: board.history)
        var leaving: [UUID] = []
        for task in byScore {
            guard let setID = board.sets.set(ofTask: task.id)?.first?.setID else { continue }
            if task.mustHappenBy != nil || (leaving.isEmpty && used + time(of: setID) <= freeTime / 2) {
                used += time(of: setID)
            } else {
                leaving.append(setID)
            }
        }
        return leaving
    }

    private static func doneTime(on day: DayContext, log: [SchedulerTask]) -> TimeInterval {
        log.filter { $0.completedAt.map(day.interval.holds) ?? false }.reduce(0) { $0 + $1.duration }
    }

    private static func send(_ setID: UUID, awayFrom index: Int, mode: DayMode, board: inout Board) {
        let input = board.input
        let movable = board.sets[setID].filter { $0.isMovable(at: input.now) }
        guard let first = movable.first, index + 1 < input.days.count else { return }
        let waits = board.sets[setID].filter { !$0.isMovable(at: input.now) }.map(\.nextStart) + [board.waitAfterDone(setID)].compactMap { $0 }
        let notBefore = max(input.days[index + 1].interval.start, waits.max() ?? .distantPast)
        let sent = placeOnFirstDay(movable, notBefore: notBefore, strictness: .strict, board: &board)
        guard let sent else {
            log("\(first.name) stays on day \(index) under \(mode.rawValue): no later day fits it")
            return
        }
        board.store(board.sets[setID].map { task in sent.first { $0.id == task.id } ?? task })
        log("\(first.name) leaves \(time(first.scheduledAt, in: board)) for \(time(sent[0].scheduledAt, in: board)): \(mode.rawValue) day")
    }
}
