import Foundation

/// Where a task stands on a day.
public enum TaskStatus: Sendable, Hashable {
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
    public func isNeglected(history: TaskHistory, on day: Date, calendar: Calendar) -> Bool {
        neglect(history: history, on: day, calendar: calendar) > 0
    }

    /// Done before and past its due day. A task never done is not overdue, even when it is neglected.
    public func isOverdue(history: TaskHistory, on day: Date, calendar: Calendar) -> Bool {
        isNeglected(history: history, on: day, calendar: calendar) && history.lastCompletion(of: id) != nil
    }

    public func status(history: TaskHistory, on day: Date, calendar: Calendar) -> TaskStatus {
        if isNeglected(history: history, on: day, calendar: calendar) {
            return .due
        }
        if isDue(history: history, on: day, calendar: calendar) {
            if cadence == nil {
                return mustHappenBy.map(TaskStatus.dueBy) ?? .someday
            }
            return .today
        }
        guard
            let dueDay = dueDay(history: history, calendar: calendar),
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: dueDay).day
        else {
            return .done
        }
        return .inDays(days)
    }
}
