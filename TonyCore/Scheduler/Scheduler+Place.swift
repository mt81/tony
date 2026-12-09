import Foundation

/// Tasks of one set waiting for a place: a new set, or the movable part of a set taken off.
struct PendingSet {
    let task: TonyTask
    let tasks: [SchedulerTask]
    /// The tasks of the set that keep their time.
    var staying: [SchedulerTask] = []
    let notBefore: Date
    /// The time to stay closest to; nil takes the earliest time that fits.
    var nearest: Date?
}

extension Scheduler {
    /// A new set for every task with none that is due, and the movable tasks taken off: from `replanFrom` on when the input
    /// asks for it, else from each task a meeting now covers.
    static func pendingSets(board: inout Board) -> [PendingSet] {
        let input = board.input
        let withSet = Set(board.sets.tasks.map(\.taskID))
        let tasks = Dictionary(input.tasks.map { ($0.id, $0) }) { first, _ in first }
        let taken = board.sets.setIDs.compactMap { setID -> PendingSet? in
            if let from = input.replanFrom {
                return takeOff(setID, from: from, nearest: false, tasks: tasks, board: &board)
            }
            guard let covered = board.sets[setID].first(where: { isCovered($0, board: board) }) else { return nil }
            return takeOff(setID, from: covered.scheduledAt, nearest: true, tasks: tasks, board: &board)
        }
        let new = input.tasks.filter { !withSet.contains($0.id) }.compactMap { newSet(of: $0, board: board) }
        return taken + new
    }

    /// A movable task a meeting now overlaps. A task the scheduler put over a meeting is not counted: it never moves for one.
    private static func isCovered(_ task: SchedulerTask, board: Board) -> Bool {
        guard task.isMovable(at: board.input.now), task.placement != .overMeeting, let index = board.dayIndex(of: task.scheduledAt) else { return false }
        return board.input.days[index...].prefix { $0.interval.start < task.interval.end }.contains { day in
            day.blocks.contains { $0.availability == .busy && $0.interval.overlaps(task.interval) }
        }
    }

    private static func newSet(of task: TonyTask, board: Board) -> PendingSet? {
        guard
            let dueDay = task.dueDay(history: board.history, calendar: board.input.calendar),
            let head = task.schedulerSet(setID: UUID(), scheduledAt: board.input.now)
        else { return nil }
        return PendingSet(task: task, tasks: head.chain.map(\.alone), notBefore: max(board.input.now, dueDay, task.notBefore ?? .distantPast))
    }

    /// The movable tasks of the set from `from` on, taken off. They never go before the task's due day, its start, now or
    /// the waits of the tasks before them.
    private static func takeOff(_ setID: UUID, from: Date, nearest: Bool, tasks: [UUID: TonyTask], board: inout Board) -> PendingSet? {
        let set = board.sets[setID]
        let now = board.input.now
        guard let first = set.first, let task = tasks[first.taskID] else { return nil }
        let moving = set.filter { $0.isMovable(at: now) && $0.scheduledAt >= from }
        guard let firstMoving = moving.first else { return nil }
        let staying = set.filter { task in !moving.contains { $0.id == task.id } }
        let waits = staying.filter { $0.scheduledAt < firstMoving.scheduledAt }.map(\.nextStart) + [board.waitAfterDone(setID)].compactMap { $0 }
        let bounds = [now, task.notBefore, task.dueDay(history: board.history, calendar: board.input.calendar)].compactMap { $0 } + waits
        board.remove(setID: setID)
        log("\(task.name) taken off from \(time(firstMoving.scheduledAt, in: board)): \(nearest ? "a meeting covers it" : "a day mode was turned off")")
        return PendingSet(task: task, tasks: moving, staying: staying, notBefore: bounds.max() ?? now, nearest: nearest ? firstMoving.scheduledAt : nil)
    }

    /// The sets a meeting covers first, by time, each to its nearest time; then the others day by day, each day taking the waiting
    /// sets in order of claim on the time, so a day's charge is worked out once as it fills. A set that fits no day goes
    /// where nothing fits; one due after the days read keeps the time it had.
    static func place(_ pending: [PendingSet], board: inout Board) {
        let order = inOrder(pending.map(\.task), input: board.input, history: board.history)
        let position = Dictionary(order.enumerated().map { ($1.id, $0) }) { first, _ in first }
        let ordered = pending.sorted { position[$0.task.id] ?? 0 < position[$1.task.id] ?? 0 }
        // Covered sets go by time, so each one changes only the charge of days not yet looked at.
        for set in ordered.filter({ $0.nearest != nil }).sorted(by: { $0.nearest ?? .distantPast < $1.nearest ?? .distantPast }) {
            keep(set, nearestFit(set, board: &board) ?? whereNothingFits(set, board: &board) ?? set.tasks, board: &board)
        }
        var waiting: [PendingSet] = []
        for set in ordered where set.nearest == nil {
            if case .onceAt(let date) = set.task.schedule, set.staying.isEmpty {
                keep(set, stacked(set.tasks, from: date), board: &board)
            } else {
                waiting.append(set)
            }
        }
        for index in board.input.days.indices where !waiting.isEmpty {
            waiting = fill(day: index, with: waiting, board: &board)
        }
        for set in waiting {
            keep(set, whereNothingFits(set, board: &board) ?? set.tasks, board: &board)
        }
    }

    /// The waiting sets that may go on the day placed there in turn, where each fits; the ones left still wait.
    private static func fill(day index: Int, with waiting: [PendingSet], board: inout Board) -> [PendingSet] {
        let day = board.input.days[index].interval
        var left: [PendingSet] = []
        for set in waiting {
            let mayGo = set.notBefore < day.end && (lastDay(of: set, board: board).map { index <= $0 } ?? true)
            guard mayGo, let placed = place(set.tasks, on: index, seek: .earliest(from: set.notBefore), strictness: .strict, board: &board) else {
                left.append(set)
                continue
            }
            keep(set, placed, board: &board)
        }
        return left
    }

    private static func keep(_ set: PendingSet, _ placed: [SchedulerTask], board: inout Board) {
        board.store((set.staying + placed).sorted { $0.scheduledAt < $1.scheduledAt })
        log("\(set.task.name) at \(time(placed[0].scheduledAt, in: board))")
    }

    /// The index of the last day by the set's end date; nil without one.
    private static func lastDay(of set: PendingSet, board: Board) -> Int? {
        set.task.mustHappenBy.map { board.dayIndex(of: $0) ?? ($0 < board.input.now ? 0 : board.input.days.count - 1) }
    }

    /// Its target day whatever it needs, in free time; else its due day, then its target day, over other tasks; else over a
    /// meeting. Nil when it is due after the days read.
    private static func whereNothingFits(_ set: PendingSet, board: inout Board) -> [SchedulerTask]? {
        let days = board.input.days
        guard let dueDay = days.firstIndex(where: { $0.interval.end > set.notBefore }) else { return nil }
        let lastDay = lastDay(of: set, board: board)
        let target = max(lastDay ?? dueDay, dueDay)
        for strictness in [Strictness.overBudget, .anywhere] where lastDay != nil || strictness == .anywhere {
            if let placed = place(set.tasks, on: target, seek: .earliest(from: set.notBefore), strictness: strictness, board: &board) {
                log("\(set.task.name) fits no day: on day \(target) with \(strictness)")
                return placed
            }
        }
        for day in target == dueDay ? [dueDay] : [dueDay, target] {
            if let placed = place(set.tasks, on: day, seek: .earliest(from: set.notBefore), strictness: .overTasks, board: &board) {
                log("\(set.task.name) has no free time: over other tasks on day \(day)")
                return placed
            }
        }
        log("\(set.task.name) has no time outside meetings on day \(dueDay): over a meeting")
        return stacked(set.tasks, from: max(set.notBefore, days[dueDay].interval.start), placement: .overMeeting)
    }

    /// The closest place that fits to its nearest time by its end date, earlier or later, earlier on a tie.
    private static func nearestFit(_ set: PendingSet, board: inout Board) -> [SchedulerTask]? {
        guard let nearest = set.nearest else { return nil }
        let lastDay = lastDay(of: set, board: board)
        let latestByEnd = lastDay.map { min(nearest, board.input.days[$0].interval.end) } ?? nearest
        let earlier = placeOnLastDay(set.tasks, notBefore: set.notBefore, startingBy: latestByEnd, board: &board)
        // Later days are searched only as far as the earlier place is before: past that, they can't be closer.
        let reach = earlier.flatMap { board.dayIndex(of: nearest.addingTimeInterval(nearest.timeIntervalSince($0[0].scheduledAt))) }
        let through = [lastDay, reach].compactMap { $0 }.min()
        let later = placeOnFirstDay(set.tasks, notBefore: max(nearest, set.notBefore), through: through, strictness: .strict, board: &board)
        guard let earlier else { return later }
        guard let later else { return earlier }
        let distanceBefore = nearest.timeIntervalSince(earlier[0].scheduledAt)
        return distanceBefore <= later[0].scheduledAt.timeIntervalSince(nearest) ? earlier : later
    }
}

extension TonyTask {
    /// The time a one-time task may start from.
    var notBefore: Date? {
        if case .onceBetween(let start, _) = schedule { start } else { nil }
    }
}
