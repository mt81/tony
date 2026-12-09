import Foundation

extension TonyTask {
    /// A new occurrence: one scheduler task per subtask, linked in order, all at `scheduledAt` until the scheduler places them.
    /// Nil when the task has no subtask.
    public func schedulerSet(setID: UUID, scheduledAt: Date) -> SchedulerTask? {
        let lastIndex = steps.count - 1
        let tasks = steps.enumerated().map { index, step in
            SchedulerTask(
                id: UUID(),
                taskID: id,
                subtaskID: step.id,
                setID: setID,
                name: step.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? name : step.name,
                icon: icon,
                duration: step.duration,
                minimumGapToNextStep: index == lastIndex ? 0 : step.minimumGapToNextStep,
                requirements: requirements.merged(with: step.requirements),
                effort: effort(of: step),
                timing: timing,
                scheduledAt: scheduledAt
            )
        }
        return SchedulerTask.linked(tasks)
    }

    private var timing: SchedulerTask.Timing {
        switch schedule {
        case .onceBetween(let start, let end): .flexible(notBefore: start, by: end)
        case .onceAt(let date): .exactlyAt(date)
        case .repeating: .flexible(notBefore: nil, by: nil)
        }
    }
}
