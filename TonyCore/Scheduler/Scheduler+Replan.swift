import Foundation

/// Placing again every movable task from a time on.
struct Replan {
    let from: Date
    let reason: String
}

/// A set whose movable tasks a replan took off: the set as it was, and which of its tasks were taken off.
struct TakenOff {
    let wholeSet: [SchedulerTask]
    let ids: Set<UUID>

    var tasks: [SchedulerTask] { wholeSet.filter { ids.contains($0.id) } }
    var staying: [SchedulerTask] { wholeSet.filter { !ids.contains($0.id) } }
}

extension Scheduler {
    /// Takes every movable task from the replan's start on off the board, keeping the rest of each set; by task.
    static func takeOff(from replan: Replan, board: inout Board) -> [UUID: TakenOff] {
        var takenOff: [UUID: TakenOff] = [:]
        for setID in board.sets.setIDs {
            guard let taskID = board.sets[setID].first?.taskID, let part = takeOff(setID: setID, from: replan.from, board: &board) else { continue }
            takenOff[taskID] = part
        }
        log("replan from \(time(replan.from, in: board)): \(replan.reason)")
        return takenOff
    }

    /// Takes the movable tasks of one set from `start` on off the board, keeping the rest of it; nil when it has none.
    static func takeOff(setID: UUID, from start: Date, board: inout Board) -> TakenOff? {
        let set = board.sets[setID]
        let ids = Set(set.filter { $0.isMovable(at: board.input.now) && $0.scheduledAt >= start }.map(\.id))
        guard !ids.isEmpty else { return nil }
        let part = TakenOff(wholeSet: set, ids: ids)
        if part.staying.isEmpty {
            board.remove(setID: setID)
        } else {
            board.store(part.staying)
        }
        return part
    }
}
