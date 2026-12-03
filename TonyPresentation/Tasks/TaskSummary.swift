import Foundation
import TonyCore

/// The two lines of text and the chip of a task row.
struct TaskSummary: Equatable {
    let subtitle: String
    let status: String
    let isNeglected: Bool

    init(task: TonyTask, completions: [Completion], context: PresentationContext) {
        let locale = context.locale
        let stepNames = task.steps.count > 1 ? task.steps.map { $0.name.lowercased(with: locale) } : []
        let steps = stepNames.isEmpty ? [] : [stepNames.formatted(.list(type: .and, width: .narrow).locale(locale))]
        subtitle = ([Self.cadenceText(for: task, context: context)] + steps).joined(separator: " · ")

        isNeglected = task.isNeglected(completions: completions, on: context.now, calendar: context.calendar)
        status = Self.statusText(for: task.status(completions: completions, on: context.now, calendar: context.calendar), context: context)
    }

    /// What repeats or is due, then the days it is limited to: "3 times a week · Mon, Wed, Fri".
    static func cadenceText(for task: TonyTask, context: PresentationContext) -> String {
        let locale = context.locale
        let weekdays = task.requirements.weekdays
        let days = context.calendar.orderedWeekdays(locale: locale).filter { weekdays.contains($0.weekday) }

        if case .repeating(let cadence) = task.schedule, !days.isEmpty, cadence.interval == Cadence.Interval(count: 1, unit: .day) {
            return localized("Every \(days.map(\.name).formatted(.list(type: .and).locale(locale)))", locale)
        }
        let schedule = scheduleText(for: task, locale: locale)
        guard !days.isEmpty else { return schedule }
        return "\(schedule) · \(days.map(\.shortName).joined(separator: ", "))"
    }

    private static func scheduleText(for task: TonyTask, locale: Locale) -> String {
        switch task.schedule {
        case .repeating(let cadence):
            guard case .lastCompletion = cadence.countedFrom else {
                return cadence.interval.text(locale: locale)
            }
            let count = cadence.interval.count
            return switch cadence.interval.unit {
            case .day: localized("Every \(count) days after last time", locale)
            case .week: localized("Every \(count) weeks after last time", locale)
            case .month: localized("Every \(count) months after last time", locale)
            case .year: localized("Every \(count) years after last time", locale)
            }
        case .goal(let goal):
            return goal.period == .day ? localized("Once a day", locale) : localized("\(goal.target) times a week", locale)
        case .once, .rest:
            guard let deadline = task.mustHappenBy else {
                return localized("No date", locale)
            }
            let day = deadline.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(locale))
            return localized("By \(day)", locale)
        }
    }

    private static func statusText(for status: TaskStatus, context: PresentationContext) -> String {
        let locale = context.locale
        switch status {
        case .progress(let done, let target):
            return "\(done.formatted(.number.locale(locale))) / \(target.formatted(.number.locale(locale)))"
        case .due:
            return localized("Due", locale)
        case .dueBy(let deadline):
            var formatStyle = Date.FormatStyle.dateTime.weekday(.abbreviated).locale(locale)
            formatStyle.timeZone = context.calendar.timeZone
            return deadline.formatted(formatStyle)
        case .someday:
            return localized("Someday", locale)
        case .today:
            return localized("Today", locale)
        case .inDays(let days):
            return localized("In \(days) days", locale)
        case .done:
            return localized("Done", locale)
        }
    }
}

extension Cadence.Interval {
    /// "Every 2 weeks", "Every month".
    func text(locale: Locale) -> String {
        switch unit {
        case .day: localized("Every \(count) days", locale)
        case .week: localized("Every \(count) weeks", locale)
        case .month: localized("Every \(count) months", locale)
        case .year: localized("Every \(count) years", locale)
        }
    }
}

extension Calendar {
    /// The seven weekdays in this calendar's order, with their names in the given locale.
    func orderedWeekdays(locale: Locale) -> [(weekday: Locale.Weekday, name: String, shortName: String)] {
        var localised = self
        localised.locale = locale
        let weekdays: [Locale.Weekday] = [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday]
        return (0..<7).map { offset in
            let index = (firstWeekday - 1 + offset) % 7
            return (weekdays[index], localised.standaloneWeekdaySymbols[index], localised.shortStandaloneWeekdaySymbols[index])
        }
    }
}
