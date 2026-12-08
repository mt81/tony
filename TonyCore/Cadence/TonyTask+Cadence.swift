import Foundation

extension TonyTask {
    func isDue(history: TaskHistory, on day: Date, calendar: Calendar) -> Bool {
        guard let dueDay = dueDay(history: history, calendar: calendar) else {
            return false
        }
        return calendar.startOfDay(for: day) >= dueDay
    }

    /// Zero until the task is overdue, then `e^x - 1` where x is the overdue time as a fraction of the cadence period.
    func neglect(history: TaskHistory, on day: Date, calendar: Calendar) -> Double {
        guard
            let periodInDays,
            let dueDay = dueDay(history: history, calendar: calendar),
            let daysOverdue = calendar.dateComponents([.day], from: dueDay, to: calendar.startOfDay(for: day)).day,
            daysOverdue > 0
        else {
            return 0
        }
        return expm1(Double(daysOverdue) / periodInDays)
    }

    /// The period of a repeating task is its interval, or when longer, a week shared among its allowed days.
    private var periodInDays: Double? {
        guard let cadence, cadence.interval.count > 0 else { return nil }
        return max(Double(cadence.interval.count) * cadence.interval.unit.approximateDays, 7 / Double(requirements.allowedDayCount))
    }

    /// The first day the task counts as due: one interval after it was last done, or the day it was created when never done.
    /// Nil when it will not come due again: a one-time task already done.
    /// It moves to the next allowed day, so a task missed on it stays due on any day until done.
    /// A one-time task with no allowed day left before its deadline keeps its own day.
    func dueDay(history: TaskHistory, calendar: Calendar) -> Date? {
        guard let unmoved = unmovedDueDay(history: history, calendar: calendar) else { return nil }
        let moved = (0..<7).lazy
            .compactMap { calendar.date(byAdding: .day, value: $0, to: unmoved) }
            .first { requirements.allows($0, calendar: calendar) }
        guard let moved else { return unmoved }
        if let deadline = mustHappenBy, moved > calendar.startOfDay(for: deadline) {
            return unmoved
        }
        return moved
    }

    private func unmovedDueDay(history: TaskHistory, calendar: Calendar) -> Date? {
        let lastDoneDay = history.lastCompletion(of: id).map { calendar.startOfDay(for: $0) }
        guard let cadence else {
            return lastDoneDay == nil ? calendar.startOfDay(for: createdAt) : nil
        }
        guard cadence.interval.count > 0 else { return nil }
        guard let lastDoneDay else { return calendar.startOfDay(for: createdAt) }
        return calendar.date(byAdding: cadence.interval.unit.component, value: cadence.interval.count, to: lastDoneDay)
    }
}

extension Calendar {
    func localeWeekday(of date: Date) -> Locale.Weekday {
        let weekdays: [Locale.Weekday] = [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday]
        return weekdays[(component(.weekday, from: date) + 6) % 7]
    }
}
