import Foundation
import TonyCore

/// The wording of the Today tab, and the request that asks the on-device model for the header line.
struct TodayWording {
    let planned: PlannedDay?
    /// The name entered in the You tab; nil when there is none.
    let userName: String?
    let context: PresentationContext

    private var timeStyle: Date.FormatStyle {
        context.timeStyle
    }

    /// Today's busy events, in start order.
    var todaysEvents: [CalendarEvent] {
        planned?.events(on: context.now, calendar: context.calendar) ?? []
    }

    /// The kind of day, its word emphasised.
    var headline: AttributedString {
        let locale = context.locale
        let kind =
            switch planned?.kind ?? .free {
            case .off: localizedAttributed("A day off", locale)
            case .lighter: localizedAttributed("A lighter day", locale)
            case .free: localizedAttributed("A free day", locale)
            case .light: localizedAttributed("A light day", locale)
            case .steady: localizedAttributed("A steady day", locale)
            case .full: localizedAttributed("A full day", locale)
            }
        guard let name = userName else { return kind }
        return localizedAttributed("\(kind), \(name)", locale)
    }

    /// The request for the header line: the state of today's tasks, never the tasks themselves.
    var headerRequest: HeaderRequest {
        let entries = (planned?.plan.items ?? []).map { item in
            HeaderRequest.Entry(title: title(of: item), start: item.interval.start, completedAt: item.completedAt)
        }
        return HeaderRequest.today(instructions: ModelInstructions.header(context.locale), entries: entries, now: context.now, calendar: context.calendar)
    }

    var nowItem: DayPlan.Item? {
        planned?.plan.nowItem(at: context.now)
    }

    func task(of item: DayPlan.Item) -> TonyTask? {
        planned?.tasks.first { $0.id == item.taskID }
    }

    func title(of step: Subtask, in task: TonyTask) -> String {
        task.hasSeveralSteps ? "\(task.name) · \(step.name)" : task.name
    }

    /// The title of the step, done or not.
    func title(of item: DayPlan.Item) -> String {
        guard !item.isDone else { return title(ofDone: item) }
        guard let task = task(of: item), let step = task.steps.first(where: { $0.id == item.stepID }) else { return "" }
        return title(of: step, in: task)
    }

    /// The title of a done step; the name it was logged with when its task was deleted.
    func title(ofDone item: DayPlan.Item) -> String {
        let name = planned?.log.first { $0.id == item.schedulerTaskID }?.name ?? ""
        guard let task = task(of: item) else { return name }
        return task.hasSeveralSteps ? "\(task.name) · \(name)" : task.name
    }

    private var history: TaskHistory {
        planned.map { TaskHistory(log: $0.log, scheduled: $0.scheduled) } ?? TaskHistory(log: [], scheduled: [])
    }

    func isNeglected(_ task: TonyTask) -> Bool {
        task.isNeglected(history: history, on: context.now, calendar: context.calendar)
    }

    func isOverdue(_ task: TonyTask) -> Bool {
        task.isOverdue(history: history, on: context.now, calendar: context.calendar)
    }

    /// The caption of an overdue task's line: it is suggested because its turn has come.
    func caption(for task: TonyTask) -> String? {
        isOverdue(task) ? localized("Its turn today", context.locale) : nil
    }

    /// An event without a title shows as busy.
    func eventTitle(_ event: CalendarEvent) -> String {
        event.title.isEmpty ? localized("Busy", context.locale) : event.title
    }
}
