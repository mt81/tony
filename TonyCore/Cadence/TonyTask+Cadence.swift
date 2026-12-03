import Foundation

public struct GoalProgress: Codable, Sendable, Hashable {
    public var done: Int
    public var target: Int
    /// Allowed days left in the period, today included.
    public var allowedDaysLeft: Int
}

extension TonyTask {
    public func isDue(completions: [Completion], on day: Date, calendar: Calendar) -> Bool {
        if case .goal(let goal) = schedule {
            return isDue(goal, completions: completions, on: day, calendar: calendar)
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
        guard case .goal(let goal) = schedule, goal.target > 0, let period = calendar.dateInterval(of: goal.period.component, for: day) else {
            return nil
        }
        let done = sessions(in: period, completions: completions, on: day, calendar: calendar).count
        let daysLeft = allowedDays(from: calendar.startOfDay(for: day), to: period.end, calendar: calendar).count
        return GoalProgress(done: done, target: goal.target, allowedDaysLeft: daysLeft)
    }

    /// The period of a repeating task is its interval, or when longer, a week shared among its allowed days.
    private var periodInDays: Double? {
        guard case .repeating(let cadence) = schedule, cadence.interval.count > 0 else { return nil }
        let allowedDays = requirements.weekdays.isEmpty ? 7 : requirements.weekdays.count
        return max(Double(cadence.interval.count) * cadence.interval.unit.approximateDays, 7 / Double(allowedDays))
    }

    /// The first day the task counts as due, given what was done up to `day`; nil when it will not come due again, and for goals.
    /// It moves to the next allowed day, so a task missed on it stays due on any day until done.
    /// A one-time task with no allowed day left before its deadline keeps its own day.
    public func dueDay(completions: [Completion], on day: Date, calendar: Calendar) -> Date? {
        guard let unmoved = unmovedDueDay(completions: completions, on: day, calendar: calendar) else { return nil }
        let moved = (0..<7).lazy
            .compactMap { calendar.date(byAdding: .day, value: $0, to: unmoved) }
            .first { allows($0, calendar: calendar) }
        guard let moved else { return unmoved }
        if let deadline = mustHappenBy, moved > calendar.startOfDay(for: deadline) {
            return unmoved
        }
        return moved
    }

    private func unmovedDueDay(completions: [Completion], on day: Date, calendar: Calendar) -> Date? {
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
        case .repeating, .goal:
            return nil
        }
    }

    /// Due while the target is not met and nothing was done today, on an allowed day. A missed allowed day of the period
    /// opens the other days left in it: one more session for each, less the sessions already done on days not allowed.
    private func isDue(_ goal: Goal, completions: [Completion], on day: Date, calendar: Calendar) -> Bool {
        guard goal.target > 0, let period = calendar.dateInterval(of: goal.period.component, for: day) else { return false }
        let today = calendar.startOfDay(for: day)
        let sessions = sessions(in: period, completions: completions, on: day, calendar: calendar)
        let sessionDays = Set(sessions.map { calendar.startOfDay(for: $0) })
        guard sessions.count < goal.target, !sessionDays.contains(today) else { return false }
        guard !allows(today, calendar: calendar) else { return true }

        let firstDay = max(period.start, calendar.startOfDay(for: createdAt))
        let missed = allowedDays(from: firstDay, to: today, calendar: calendar).count { !sessionDays.contains($0) }
        return missed > sessions.count { !allows($0, calendar: calendar) }
    }

    private func sessions(in period: DateInterval, completions: [Completion], on day: Date, calendar: Calendar) -> [Date] {
        doneDates(completions: completions, upTo: day, calendar: calendar).filter { period.start <= $0 && $0 < period.end }
    }

    private func allows(_ date: Date, calendar: Calendar) -> Bool {
        requirements.weekdays.isEmpty || requirements.weekdays.contains(calendar.localeWeekday(of: date))
    }

    /// The allowed days from `start` up to, not including, `end`.
    private func allowedDays(from start: Date, to end: Date, calendar: Calendar) -> [Date] {
        var days: [Date] = []
        var day = start
        while day < end {
            if allows(day, calendar: calendar) {
                days.append(day)
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return days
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
