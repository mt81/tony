import Foundation
import MemberwiseInit

/// Everything one run of the scheduler is made from.
@MemberwiseInit
public struct SchedulerInput: Sendable {
    public var tasks: [TonyTask]
    /// The first undone task of each set; each links to the rest of its set.
    public var list: [SchedulerTask]
    /// The done tasks.
    public var log: [SchedulerTask]
    /// Today first, then the days after it, as many as were read.
    public var days: [DayContext]
    /// The mode of each day that has one, by the start of the day.
    public var modes: [Date: DayMode]
    public var now: Date
    /// A run that places every movable task from that time on again.
    public var replanFrom: Date?
    public var energy: EnergyContext
    public var calendar: Calendar
    public var configuration: SchedulerConfiguration
}

/// What one run of the scheduler gives back.
struct SchedulerOutput {
    /// The first undone task of each set.
    let list: [SchedulerTask]
    /// The tasks that fit no day read while more days could hold them; the list is not final while there are any.
    let needsMoreDaysFor: [String]

    var needsMoreDays: Bool { !needsMoreDaysFor.isEmpty }
}

extension Scheduler {
    /// The one scheduling function: the scheduler list after this run, and whether it needs more days. Placed tasks keep their time, except:
    /// when a meeting now overlaps a movable task, or the input asks for it, every movable task from then on is placed again;
    /// the tasks a day mode takes off a day go to the next day that fits. A task with no undone set gets a new one.
    /// A task scheduled before now, at a set time or placed by the user is not touched.
    static func schedule(_ input: SchedulerInput) -> SchedulerOutput {
        var board = Board(input, heads: input.list)
        dropSetsOfDeletedTasks(&board)
        let replan = replanStart(board)
        holdBackForWaits(&board)
        placeSets(&board, replanningFrom: replan)
        applyDayModes(&board)
        return SchedulerOutput(list: board.list, needsMoreDaysFor: board.needsMoreDaysFor)
    }

    private static func dropSetsOfDeletedTasks(_ board: inout Board) {
        let existing = Set(board.input.tasks.map(\.id))
        for setID in board.sets.setIDs {
            guard let task = board.sets[setID].first, !existing.contains(task.taskID) else { continue }
            board.remove(setID: setID)
            log("set of \(task.name) dropped: its task is gone")
        }
    }

    /// The earliest of the start of a meeting that overlaps a movable task and the time the input asks to replan from.
    /// A task the scheduler put over a meeting is not counted: it never starts a replan.
    private static func replanStart(_ board: Board) -> Replan? {
        let input = board.input
        let busy = input.days.flatMap { $0.blocks.filter { $0.availability == .busy }.map(\.interval) }
        let movable = board.sets.tasks.filter { $0.isMovable(at: input.now) && $0.placement != .overMeeting }
        let meeting = busy.filter { block in movable.contains { $0.interval.overlaps(block) } }.map(\.start).min()
        let starts = [meeting.map { Replan(from: $0, reason: "a meeting overlaps a task") },
                      input.replanFrom.map { Replan(from: $0, reason: "a day mode was turned off") }]
        return starts.compactMap { $0 }.min { $0.from < $1.from }
    }

    /// A movable task that now starts before the wait of the task before it moves to the first time that fits after it.
    private static func holdBackForWaits(_ board: inout Board) {
        for setID in board.sets.setIDs {
            var current = board.sets[setID]
            for index in current.indices.dropFirst() {
                let task = current[index]
                let earliest = current[index - 1].nextStart
                guard task.isMovable(at: board.input.now), earliest > task.scheduledAt else { continue }
                let moved = placeOnFirstDay([task], notBefore: earliest, strictness: .overBudget, board: &board)?.first
                    ?? task.with(scheduledAt: earliest, placement: .scheduler)
                current[index] = moved
                board.store(current)
                log("\(task.name) moved to \(time(moved.scheduledAt, in: board)): after the wait of the task before it")
            }
        }
    }
}

extension SchedulerTask {
    /// Not at a set time, not placed by the user, and not started before now.
    func isMovable(at now: Date) -> Bool {
        if case .exactlyAt = timing { return false }
        guard placement != .user else { return false }
        return scheduledAt >= now
    }

    /// The earliest the task after it may start.
    var nextStart: Date {
        interval.end.addingTimeInterval(minimumGapToNextStep)
    }
}
