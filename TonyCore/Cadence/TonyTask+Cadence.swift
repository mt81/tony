import Foundation

public struct GoalProgress: Codable, Sendable, Hashable {
    public var done: Int
    public var target: Int
    /// Allowed days left in the period, today included.
    public var allowedDaysLeft: Int
}

extension TonyTask {
    public func isDue(completions: [Completion], on day: Date, calendar: Calendar) -> Bool {
        if case .goal = schedule {
            guard let progress = goalProgress(completions: completions, on: day, calendar: calendar) else {
                return false
            }
            return progress.done < progress.target
        }
        guard let dueDay = dueDay(completions: completions, on: day, calendar: calendar) else {
            return false
        }
        return calendar.startOfDay(for: day) >= dueDay
    }

    /// Zero until the task is overdue, then `e^x - 1` where x is the overdue time as a fraction of the cadence period.
    public func neglect(completions: [Completion], on day: Date, calendar: Calendar) -> Double {
        guard
            let periodInDays,
            let dueDay = dueDay(completions: completions, on: day, calendar: calendar),
            let daysOverdue = calendar.dateComponents([.day], from: dueDay, to: calendar.startOfDay(for: day)).day,
            daysOverdue > 0
        else {
            return 0
        }
        return expm1(Double(daysOverdue) / periodInDays)
    }

    public func goalProgress(completions: [Completion], on day: Date, calendar: Calendar) -> GoalProgress? {
        guard
            case .goal(let goal) = schedule,
            goal.period == .week,
            goal.target > 0,
            let week = calendar.dateInterval(of: .weekOfYear, for: day),
            let daysLeft = calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: week.end).day
        else {
            return nil
        }
        let done = doneDates(completions: completions, upTo: day, calendar: calendar)
            .count { $0 >= week.start }
        return GoalProgress(done: done, target: goal.target, allowedDaysLeft: daysLeft)
    }

    private var periodInDays: Double? {
        switch schedule {
        case .repeating(let cadence) where cadence.interval.count > 0:
            Double(cadence.interval.count) * cadence.interval.unit.approximateDays
        case .goal(let goal) where goal.target > 0:
            7 / Double(goal.target)
        default:
            nil
        }
    }

    /// The first day the task counts as due, given what was done up to `day`; nil when it will not come due again.
    /// For a weekly quota it is the day a full week has passed without a session, which only drives neglect.
    public func dueDay(completions: [Completion], on day: Date, calendar: Calendar) -> Date? {
        let lastDone = doneDates(completions: completions, upTo: day, calendar: calendar).max()
        let lastDoneDay = lastDone.map { calendar.startOfDay(for: $0) }
        let createdDay = calendar.startOfDay(for: createdAt)

        switch schedule {
        case .once, .rest:
            return lastDoneDay == nil ? createdDay : nil
        case .repeating(let cadence) where cadence.interval.count > 0:
            let interval = cadence.interval
            switch cadence.countedFrom {
            case .lastCompletion:
                guard let lastDoneDay else { return createdDay }
                return calendar.date(byAdding: interval.unit.component, value: interval.count, to: lastDoneDay)
            case .schedule(let start):
                let firstCandidate = lastDoneDay.flatMap { calendar.date(byAdding: .day, value: 1, to: $0) } ?? createdDay
                return firstOccurrence(of: interval, from: calendar.startOfDay(for: start), onOrAfter: firstCandidate, calendar: calendar)
            }
        case .goal(let goal) where goal.target > 0:
            return calendar.date(byAdding: .day, value: 7, to: lastDoneDay ?? createdDay)
        default:
            return nil
        }
    }

    /// Each occurrence is counted from the start, so the 31st of every month falls on the last day of shorter months.
    private func firstOccurrence(of interval: Cadence.Interval, from start: Date, onOrAfter day: Date, calendar: Calendar) -> Date? {
        func occurrence(_ index: Int) -> Date? {
            calendar.date(byAdding: interval.unit.component, value: index * interval.count, to: start)
        }
        guard day > start else { return start }
        let unitsSinceStart = calendar.dateComponents([interval.unit.component], from: start, to: day).value(for: interval.unit.component) ?? 0
        var index = max(0, unitsSinceStart / interval.count)
        while let date = occurrence(index), date < day {
            index += 1
        }
        return occurrence(index)
    }

    private func doneDates(completions: [Completion], upTo day: Date, calendar: Calendar) -> [Date] {
        guard let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: day)) else {
            return []
        }
        return completions
            .filter { $0.taskID == id && $0.stepID == nil && $0.outcome == .done && $0.date < nextDay }
            .map(\.date)
    }
}

extension Calendar {
    func localeWeekday(of date: Date) -> Locale.Weekday {
        let weekdays: [Locale.Weekday] = [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday]
        return weekdays[(component(.weekday, from: date) + 6) % 7]
    }
}
