import Foundation
import TonyCore

/// The templated sentences of the Today tab, and the request that asks the on-device model to reword the briefing.
struct TodayWording {
    let planned: PlannedDay?
    /// The name entered in the You tab; nil when there is none.
    let userName: String?
    let context: PresentationContext

    private var timeStyle: Date.FormatStyle {
        context.timeStyle
    }

    /// The meeting blocks that are not over yet.
    var busyBlocks: [DayContext.Block] {
        planned?.context.busyBlocks(after: context.now) ?? []
    }

    /// Today's busy events, in start order.
    var todaysEvents: [CalendarEvent] {
        planned?.events(on: context.now, calendar: context.calendar) ?? []
    }

    private var plannedTasks: [TonyTask] {
        planned?.plannedTasks ?? []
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

    var briefing: String {
        let locale = context.locale
        let tasks = plannedTasks
        var sentences: [String] = []
        if tasks.isEmpty {
            sentences.append(localized("Nothing needs you today. Enjoy it.", locale))
        } else {
            let names = tasks.map(\.name).formatted(.list(type: .and).locale(locale))
            sentences.append(localized("\(tasks.count) things would be nice today: \(names).", locale))
        }
        let meetings = todaysEvents.filter { $0.interval.end > context.now }
        if let next = meetings.first {
            sentences.append(localized("You have \(meetings.count) meetings left today, the next at \(next.interval.start.formatted(timeStyle)).", locale))
        }
        return (sentences + overdueSentences).joined(separator: " ")
    }

    /// The overdue tasks on today, suggested without guilt; when other tasks are overdue too, that a few more bring the rhythm back.
    var overdueSentences: [String] {
        let locale = context.locale
        let overdue = planned?.overdueTasks(on: context.now, calendar: context.calendar) ?? (planned: [], others: [])
        guard !overdue.planned.isEmpty else { return [] }
        let names = overdue.planned.map(\.name).formatted(.list(type: .and).locale(locale))
        var sentences = [
            overdue.planned.count == 1
                ? localized("\(names) is a good one for today.", locale)
                : localized("\(names) are good ones for today.", locale)
        ]
        if !overdue.others.isEmpty {
            sentences.append(localized("A few more like it and you're back in rhythm.", locale))
        }
        return sentences
    }

    /// The plan as the model reads it, in the user's language, with the facts its answer is checked against.
    var briefingRequest: BriefingRequest {
        let (calendar, locale) = (context.calendar, context.locale)
        func minutes(_ date: Date) -> Int {
            let time = calendar.dateComponents([.hour, .minute], from: date)
            return (time.hour ?? 0) * 60 + (time.minute ?? 0)
        }
        let planItems = planned?.plan.undone ?? []
        let items = planItems.compactMap { item -> BriefingRequest.Item? in
            guard let task = task(of: item), let step = task.steps.first(where: { $0.id == item.stepID }) else { return nil }
            return BriefingRequest.Item(
                time: item.interval.start.formatted(timeStyle),
                title: title(of: step, in: task)
            )
        }
        var footer = busyBlocks.map { block in
            localized("Busy from \(block.interval.start.formatted(timeStyle)) to \(block.interval.end.formatted(timeStyle))", locale)
        }
        if items.isEmpty {
            footer.append(localized("Nothing is planned today.", locale))
        }
        footer += overdueSentences
        let plannedIDs = Set(planItems.map(\.taskID))

        return BriefingRequest(
            instructions: ModelInstructions.briefing(locale),
            header: [context.now.formatted(context.dayStyle)],
            items: items,
            footer: footer,
            allowedMinutes: Set(planItems.map { minutes($0.interval.start) } + busyBlocks.flatMap { [minutes($0.interval.start), minutes($0.interval.end)] }),
            otherTaskNames: (planned?.tasks ?? []).filter { !plannedIDs.contains($0.id) }.map(\.name)
        )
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
