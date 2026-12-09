import Foundation

/// Where one set may go: the days it may use, and whether days after the ones read could hold it too.
struct Placing {
    let set: [SchedulerTask]
    let notBefore: Date
    /// The first day it may use: the one `notBefore` falls on.
    let firstDay: Int
    /// The last day it may use; nil without an end date. Today when the end date is past, the last day read when it is after them.
    let lastDay: Int?
    let reachesPastDaysRead: Bool

    /// Nil when `notBefore` is after the days read.
    init?(_ set: [SchedulerTask], of task: TonyTask, notBefore: Date, board: Board) {
        let days = board.input.days
        guard let firstDay = days.firstIndex(where: { $0.interval.end > notBefore }) else { return nil }
        self.set = set
        self.notBefore = notBefore
        self.firstDay = firstDay
        let end = task.mustHappenBy
        lastDay = end.map { board.dayIndex(of: $0) ?? ($0 < board.input.now ? 0 : days.count - 1) }
        reachesPastDaysRead = end.map { $0 >= (days.last?.interval.end ?? .distantPast) } ?? true
    }

    /// The day it goes on when none fits it: its last day, or its first without an end date.
    var targetDay: Int {
        max(lastDay ?? firstDay, firstDay)
    }
}

/// A set that a placement pushed off a day, and the time it is placed again from.
struct Pushed {
    let part: TakenOff
    let task: TonyTask
    let from: Date
}

/// Where a set was put, and the sets it pushed off the day to make room.
struct PlacedSet {
    let tasks: [SchedulerTask]
    /// In the order to place them again.
    var pushed: [Pushed] = []
}

extension [DayContext] {
    /// Whether the last 7 days hold no meeting and none of the tasks: then more days would not help.
    func lastWeekIsEmpty(of tasks: [SchedulerTask]) -> Bool {
        let week = suffix(7)
        guard let start = week.first?.interval.start, let end = week.last?.interval.end else { return true }
        let interval = DateInterval(start: start, end: Swift.max(end, start))
        return !week.contains { $0.blocks.contains { $0.availability == .busy } } && !tasks.contains { $0.interval.overlaps(interval) }
    }
}

extension Scheduler {
    private enum Fit<Value> {
        case placed(Value)
        case none
        case needsMoreDays
    }

    /// Where the set goes, by these steps, each when the one before found no place:
    /// the first day it fits strictly, by its end date; its target day, whatever it needs, in free time;
    /// that day with as few movable tasks of other sets pushed off it as it takes; without an end date, the first day with free time for it;
    /// its due day over other tasks, never over a meeting, or over a meeting when that day has no time outside them.
    /// Nil when it is due after the days read, or needs more days.
    static func placed(_ set: [SchedulerTask], of task: TonyTask, notBefore: Date, board: inout Board) -> PlacedSet? {
        guard let placing = Placing(set, of: task, notBefore: notBefore, board: board) else { return nil }
        switch fitting(placing, .strict, board: &board) {
        case .placed(let tasks): return PlacedSet(tasks: tasks)
        case .needsMoreDays: return nil
        case .none: break
        }
        if let tasks = placedOnTargetDay(placing, board: &board) {
            log("\(set[0].name) fits no day: placed on day \(placing.targetDay) whatever it needs")
            return PlacedSet(tasks: tasks)
        }
        switch pushing(placing, board: &board) {
        case .placed(let placed): return placed
        case .needsMoreDays: return nil
        case .none: break
        }
        if placing.lastDay == nil {
            switch fitting(placing, .anywhere, board: &board) {
            case .placed(let tasks):
                log("\(set[0].name) has no room on day \(placing.targetDay): placed on the next day with free time")
                return PlacedSet(tasks: tasks)
            case .needsMoreDays: return nil
            case .none: break
            }
        }
        return PlacedSet(tasks: placedOverTasks(placing, board: &board))
    }

    /// The first day from `notBefore` where all of it fits, by its end date; asks for more days when it reached the last day read and more could help.
    private static func fitting(_ placing: Placing, _ strictness: Strictness, board: inout Board) -> Fit<[SchedulerTask]> {
        let tasks = placeOnFirstDay(placing.set, notBefore: placing.notBefore, through: placing.lastDay, strictness: strictness, board: &board)
        if let tasks {
            return .placed(tasks)
        }
        return placing.reachesPastDaysRead ? askingForMoreDays(placing, board: &board) : .none
    }

    /// `.needsMoreDays` unless the last 7 days read hold no meeting and no task: then more days would not help.
    private static func askingForMoreDays<Value>(_ placing: Placing, board: inout Board) -> Fit<Value> {
        guard !board.input.days.lastWeekIsEmpty(of: board.sets.tasks) else { return .none }
        board.askForMoreDays(for: placing.set[0].name)
        log("\(placing.set[0].name) fits no day read: more days are needed")
        return .needsMoreDays
    }

    /// With an end date: on the last day, over the budget if it must. Without: on the due day, whatever it needs.
    private static func placedOnTargetDay(_ placing: Placing, board: inout Board) -> [SchedulerTask]? {
        let strictnesses: [Strictness] = placing.lastDay == nil ? [.anywhere] : [.overBudget, .anywhere]
        for strictness in strictnesses {
            if let placed = place(placing.set, on: placing.targetDay, notBefore: placing.notBefore, strictness: strictness, board: &board) {
                return placed
            }
        }
        return nil
    }

    /// The target day with the movable tasks of other sets taken off it, the lowest priority first, one set at a time until
    /// the set has room. A set that could not be placed again by its end date is not pushed. The board stays as it was when
    /// the set has no room. Pushing off the last day read needs more days.
    private static func pushing(_ placing: Placing, board: inout Board) -> Fit<PlacedSet> {
        let days = board.input.days
        let day = days[placing.targetDay].interval
        let victims = lowestPriorityFirst(onDay: day, besides: placing.set[0].setID, board: board)
        guard !victims.isEmpty else { return .none }
        guard placing.targetDay + 1 < days.count else { return askingForMoreDays(placing, board: &board) }
        var attempt = board
        var pushed: [Pushed] = []
        for task in victims {
            var trial = attempt
            guard
                let setID = trial.sets.set(ofTask: task.id)?.first?.setID,
                let part = takeOff(setID: setID, from: day.start, board: &trial),
                canBePlacedAgain(part, of: task, from: day.end, board: trial)
            else { continue }
            attempt = trial
            pushed.append(Pushed(part: part, task: task, from: day.end))
            if let tasks = placedOnTargetDay(placing, board: &attempt) {
                board = attempt
                for task in pushed.map(\.task) {
                    log("\(task.name) pushed off day \(placing.targetDay): \(placing.set[0].name) has no room")
                }
                return .placed(PlacedSet(tasks: tasks, pushed: pushed.reversed()))
            }
        }
        return .none
    }

    /// Always for a set with no end date; with one, when the set placed again ends by it. `board` has the set taken off.
    private static func canBePlacedAgain(_ part: TakenOff, of task: TonyTask, from: Date, board: Board) -> Bool {
        guard let end = task.mustHappenBy else { return true }
        var trial = board
        let notBefore = notBeforeAgain(part, of: task, from: from, board: board)
        guard let placed = placed(part.tasks, of: task, notBefore: notBefore, board: &trial) else { return false }
        return placed.tasks.allSatisfy { $0.interval.end <= end }
    }

    /// The tasks of the sets that have a movable task on the day, the reverse of the order they are placed in.
    private static func lowestPriorityFirst(onDay day: DateInterval, besides setID: UUID, board: Board) -> [TonyTask] {
        let input = board.input
        let setIDs = board.sets.setIDs.filter { id in
            id != setID && board.sets[id].contains { $0.isMovable(at: input.now) && day.holds($0.scheduledAt) }
        }
        let taskIDs = Set(setIDs.compactMap { board.sets[$0].first?.taskID })
        return inOrder(input.tasks.filter { taskIDs.contains($0.id) }, input: input, history: board.history).reversed()
    }

    /// On its due day over other tasks, in the free time outside meetings. Where that day has none that holds it, over a meeting.
    private static func placedOverTasks(_ placing: Placing, board: inout Board) -> [SchedulerTask] {
        let name = placing.set[0].name
        if let placed = place(placing.set, on: placing.firstDay, notBefore: placing.notBefore, strictness: .overTasks, board: &board) {
            log("\(name) has no free time: placed over other tasks at \(time(placed[0].scheduledAt, in: board))")
            return placed
        }
        log("\(name) has no time outside meetings on its due day: placed over a meeting")
        return stacked(placing.set, from: max(placing.notBefore, board.input.days[placing.firstDay].interval.start), placement: .overMeeting)
    }
}
