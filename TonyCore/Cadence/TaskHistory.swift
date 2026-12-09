import Foundation

/// What was done of each task: the task log, and which sets still have a subtask to do.
public struct TaskHistory: Sendable, Hashable {
    let log: [SchedulerTask]
    private let openSetIDs: Set<UUID>

    /// `scheduled` is the scheduler list, whole or as its first tasks.
    public init(log: [SchedulerTask], scheduled: [SchedulerTask]) {
        self.log = log
        openSetIDs = Set(scheduled.map(\.setID))
    }

    /// When the task was last done: among its sets with nothing left to do, the latest one's first completion.
    func lastCompletion(of taskID: UUID) -> Date? {
        Dictionary(grouping: log.filter { $0.taskID == taskID && !openSetIDs.contains($0.setID) }, by: \.setID)
            .values
            .compactMap { set in set.compactMap(\.completedAt).min() }
            .max()
    }
}
