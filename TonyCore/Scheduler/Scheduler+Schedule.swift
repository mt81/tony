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
    /// Today first, then the days after it, as many as a new set is searched.
    public var days: [DayContext]
    /// The mode of each day that has one, by the start of the day.
    public var modes: [Date: DayMode]
    public var now: Date
    public var energy: EnergyContext
    public var calendar: Calendar
    public var configuration: SchedulerConfiguration
}

extension Scheduler {
    /// The one scheduling function: the scheduler list after this run. Placed tasks keep their time, except:
    /// a future task a meeting now overlaps moves to the next free time that fits; the tasks a day mode takes off a day go to
    /// the next day that fits. A task with no undone set gets a new one. A task scheduled before now, or placed by the user, is not touched.
    static func schedule(_ input: SchedulerInput) -> [SchedulerTask] {
        var board = Board(input, heads: input.list)
        dropSetsOfDeletedTasks(&board)
        moveOffMeetings(&board)
        placeNewSets(&board)
        applyDayModes(&board)
        return board.list
    }

    private static func dropSetsOfDeletedTasks(_ board: inout Board) {
        let existing = Set(board.input.tasks.map(\.id))
        for setID in board.sets.setIDs {
            guard let task = board.sets[setID].first, !existing.contains(task.taskID) else { continue }
            board.remove(setID: setID)
            log("set of \(task.name) dropped: its task is gone")
        }
    }

    /// A future task that a meeting overlaps moves, alone, to the next free time that fits; the tasks after it in its set
    /// move only as far as their waits need.
    private static func moveOffMeetings(_ board: inout Board) {
        let busy = board.input.days.flatMap { $0.blocks.filter { $0.availability == .busy }.map(\.interval) }
        guard !busy.isEmpty else { return }
        for setID in board.sets.setIDs {
            var current = board.sets[setID]
            for index in current.indices {
                let task = current[index]
                guard task.isMovable(at: board.input.now) else { continue }
                let earliest = index > 0 ? current[index - 1].nextStart : task.scheduledAt
                let needed = max(task.scheduledAt, earliest)
                guard needed > task.scheduledAt || busy.contains(where: { $0.overlaps(task.interval) }) else { continue }
                let moved = placeOnFirstDay([task], notBefore: needed, strictness: .overBudget, board: &board)?.first
                    ?? task.with(scheduledAt: needed)
                guard moved.scheduledAt != task.scheduledAt else { continue }
                current[index] = moved
                board.store(current)
                log("\(task.name) moved to \(time(moved.scheduledAt, in: board)): \(needed > task.scheduledAt ? "after the wait of the task before it" : "a meeting overlaps it")")
            }
        }
    }
}

extension SchedulerTask {
    /// Not at a set time, not placed by the user, and not started before now.
    func isMovable(at now: Date) -> Bool {
        if case .exactlyAt = timing { return false }
        guard !placedByUser else { return false }
        return scheduledAt >= now
    }

    /// The earliest the task after it may start.
    var nextStart: Date {
        interval.end.addingTimeInterval(minimumGapToNextStep)
    }
}
