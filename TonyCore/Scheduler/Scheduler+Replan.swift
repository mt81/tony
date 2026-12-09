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
            let set = board.sets[setID]
            let ids = Set(set.filter { $0.isMovable(at: board.input.now) && $0.scheduledAt >= replan.from }.map(\.id))
            guard !ids.isEmpty, let taskID = set.first?.taskID else { continue }
            let part = TakenOff(wholeSet: set, ids: ids)
            takenOff[taskID] = part
            if part.staying.isEmpty {
                board.remove(setID: setID)
            } else {
                board.store(part.staying)
            }
        }
        log("replan from \(time(replan.from, in: board)): \(replan.reason)")
        return takenOff
    }
}
