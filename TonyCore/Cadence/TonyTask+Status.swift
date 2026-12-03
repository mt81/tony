import Foundation

/// Where a task stands on a day.
public enum TaskStatus: Sendable, Hashable {
    case progress(done: Int, target: Int)
    /// Past its due day.
    case due
    /// Due today, by the deadline of a one-time task.
    case dueBy(Date)
    /// A one-time task with no deadline.
    case someday
    case today
    case inDays(Int)
    case done
}

extension TonyTask {
    public func isNeglected(completions: [Completion], on day: Date, calendar: Calendar) -> Bool {
        neglect(completions: completions, on: day, calendar: calendar) > 0
    }

    /// Done before and past its due day. A task never done is not overdue, even when it is neglected.
    public func isOverdue(completions: [Completion], on day: Date, calendar: Calendar) -> Bool {
        isNeglected(completions: completions, on: day, calendar: calendar)
            && completions.contains { $0.taskID == id && $0.stepID == nil && $0.outcome == .done }
    }

    public func status(completions: [Completion], on day: Date, calendar: Calendar) -> TaskStatus {
        if let progress = goalProgress(completions: completions, on: day, calendar: calendar) {
            return .progress(done: progress.done, target: progress.target)
        }
        if isNeglected(completions: completions, on: day, calendar: calendar) {
            return .due
        }
        if isDue(completions: completions, on: day, calendar: calendar) {
            if cadence == nil {
                return mustHappenBy.map(TaskStatus.dueBy) ?? .someday
            }
            return .today
        }
        guard
            let dueDay = dueDay(completions: completions, on: day, calendar: calendar),
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: dueDay).day
        else {
            return .done
        }
        return .inDays(days)
    }
}
