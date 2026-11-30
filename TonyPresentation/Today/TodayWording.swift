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
        (planned?.context.blocks ?? []).filter { $0.availability == .busy && $0.interval.end > context.now }
    }

    /// Yesterday's tasks waiting for an answer before today is planned.
    var unchecked: [TonyTask] {
        planned?.unchecked ?? []
    }

    private var plannedTasks: [TonyTask] {
        var seen: Set<UUID> = []
        return (planned?.plan.items ?? []).compactMap { item in
            seen.insert(item.taskID).inserted ? task(of: item) : nil
        }
    }

    /// The kind of day, its word emphasised; a greeting while yesterday's list waits.
    var headline: AttributedString {
        let locale = context.locale
        if !unchecked.isEmpty {
            return userName.map { localizedAttributed("Good morning, \($0)", locale) } ?? localizedAttributed("Good morning", locale)
        }
        let kind =
            switch (planned?.mode, plannedTasks.count) {
            case (.skip, _): localizedAttributed("A day off", locale)
            case (.lighter, _): localizedAttributed("A lighter day", locale)
            case (nil, 0): localizedAttributed("A free day", locale)
            case (nil, 1...2): localizedAttributed("A light day", locale)
            case (nil, 3...4): localizedAttributed("A steady day", locale)
            default: localizedAttributed("A full day", locale)
            }
        guard let name = userName else { return kind }
        return localizedAttributed("\(kind), \(name)", locale)
    }

    var briefing: String {
        let locale = context.locale
        if !unchecked.isEmpty {
            return localized("Before Tony plans today, \(unchecked.count) things from yesterday are still open.", locale)
        }
        let tasks = plannedTasks
        var sentences: [String] = []
        if tasks.isEmpty {
            sentences.append(localized("Nothing needs you today. Enjoy it.", locale))
        } else {
            let names = tasks.map(\.name).formatted(.list(type: .and).locale(locale))
            sentences.append(localized("\(tasks.count) things would be nice today: \(names).", locale))
        }
        let meetings = (planned?.events ?? []).filter { $0.interval.end > context.now }
        if let next = meetings.first {
            sentences.append(localized("You have \(meetings.count) meetings left today, the next at \(next.interval.start.formatted(timeStyle)).", locale))
        }
        return (sentences + energySentences).joined(separator: " ")
    }

    /// The tasks that left today for its energy and are on a later day, with that day.
    private var movedForEnergy: [(task: TonyTask, day: Date)] {
        guard let planned else { return [] }
        let today = Set(planned.plan.items.map(\.taskID))
        return planned.plan.movedForEnergy.compactMap { taskID in
            guard
                !today.contains(taskID),
                let task = planned.tasks.first(where: { $0.id == taskID }),
                let day = planned.week.days.dropFirst().first(where: { $0.plan.items.contains { $0.taskID == taskID } })
            else { return nil }
            return (task, day.date)
        }
    }

    /// What energy changed in the plan: the tasks it moved, and the rest it proposes. Empty when it changed nothing.
    var energySentences: [String] {
        let locale = context.locale
        let weekday = Date.FormatStyle(timeZone: context.calendar.timeZone).weekday(.wide).locale(locale)
        let moves = movedForEnergy.map { task, day in
            localized("\(task.name) moves to \(day.formatted(weekday)) to save your energy.", locale)
        }
        let rests = (planned?.plan.rests ?? []).compactMap { rest -> String? in
            guard
                let item = planned?.plan.items.first(where: { $0.stepID == rest.beforeStepID }),
                let task = task(of: item),
                let step = task.steps.first(where: { $0.id == item.stepID })
            else { return nil }
            return localized("A short nap before \(title(of: step, in: task)) would save your energy.", locale)
        }
        return moves + rests
    }

    /// The plan as the model reads it, in the user's language, with the facts its answer is checked against.
    var briefingRequest: BriefingRequest {
        let (calendar, locale) = (context.calendar, context.locale)
        func minutes(_ date: Date) -> Int {
            let time = calendar.dateComponents([.hour, .minute], from: date)
            return (time.hour ?? 0) * 60 + (time.minute ?? 0)
        }
        let planItems = planned?.plan.items ?? []
        let items = planItems.compactMap { item -> BriefingRequest.Item? in
            guard let task = task(of: item), let step = task.steps.first(where: { $0.id == item.stepID }) else { return nil }
            return BriefingRequest.Item(
                time: item.interval.start.formatted(timeStyle),
                title: title(of: step, in: task),
                reason: reason(for: item, step: step, task: task)
            )
        }
        var footer = busyBlocks.map { block in
            localized("Busy from \(block.interval.start.formatted(timeStyle)) to \(block.interval.end.formatted(timeStyle))", locale)
        }
        if items.isEmpty {
            footer.append(localized("Nothing is planned today.", locale))
        }
        footer += energySentences
        let plannedIDs = Set(planItems.map(\.taskID)).union(movedForEnergy.map(\.task.id))

        return BriefingRequest(
            instructions: ModelInstructions.briefing(locale),
            header: [context.now.formatted(context.dayStyle)],
            items: items,
            footer: footer,
            allowedMinutes: Set(planItems.map { minutes($0.interval.start) } + busyBlocks.flatMap { [minutes($0.interval.start), minutes($0.interval.end)] }),
            otherTaskNames: (planned?.tasks ?? []).filter { !plannedIDs.contains($0.id) }.map(\.name)
        )
    }

    /// The first item not over yet when it starts within a quarter of an hour: the moment to do it is now.
    var nowItem: DayPlan.Item? {
        guard
            let item = planned?.plan.items.first(where: { $0.interval.end > context.now }),
            item.interval.start <= context.now.addingTimeInterval(15 * 60)
        else {
            return nil
        }
        return item
    }

    func task(of item: DayPlan.Item) -> TonyTask? {
        planned?.tasks.first { $0.id == item.taskID }
    }

    func title(of step: Step, in task: TonyTask) -> String {
        task.steps.count > 1 ? "\(task.name) · \(step.name)" : task.name
    }

    func isNeglected(_ task: TonyTask) -> Bool {
        task.neglect(completions: planned?.completions ?? [], on: context.now, calendar: context.calendar) > 0
    }

    func reason(for item: DayPlan.Item, step: Step, task: TonyTask) -> String {
        let locale = context.locale
        if isNeglected(task), let days = daysSinceLastDone(task) {
            return localized("\(days) days since last time", locale)
        }
        let nextMeetings = busyBlocks.first { $0.interval.start >= item.interval.start }
        let placement =
            switch item.reason {
            case .beforeBlock:
                nextMeetings.map { localized("Before your \($0.interval.start.formatted(timeStyle)) meetings.", locale) }
                    ?? localized("The first moment that fits.", locale)
            case .afterBlock: localized("Right after your meetings.", locale)
            case .needsEvening: localized("Kept for the evening.", locale)
            case .earliestFit: localized("The first moment that fits.", locale)
            }
        return step.mode == .background ? "\(placement) \(localized("It runs on its own.", locale))" : placement
    }

    /// Events in a row, for the timeline: their titles, the first two then how many more, and until when they last,
    /// or how long the one event lasts.
    func meetings(_ events: [CalendarEvent]) -> (title: String, detail: String) {
        let locale = context.locale
        let titles = events.map { eventTitle($0) }
        let shown = titles.count > 2 ? Array(titles.prefix(2)) + [localized("\(titles.count - 2) more", locale)] : titles
        let end = events.map(\.interval.end).max() ?? context.now
        let detail =
            if events.count == 1, let event = events.first {
                TaskEditor.durationText(minutes: Int(event.interval.duration / 60), locale: locale)
            } else {
                localized("until \(end.formatted(timeStyle))", locale)
            }
        return (shown.joined(separator: " · "), detail)
    }

    /// An event without a title shows as busy.
    func eventTitle(_ event: CalendarEvent) -> String {
        event.title.isEmpty ? localized("Busy", context.locale) : event.title
    }

    func tileDetail(for task: TonyTask) -> String {
        let (now, calendar, locale) = (context.now, context.calendar, context.locale)
        let completions = planned?.completions ?? []
        if let progress = task.weeklyQuotaProgress(completions: completions, on: now, calendar: calendar) {
            return localized("\(progress.done) of \(progress.target) this week", locale)
        }
        if daysSinceLastDone(task) == 0 {
            return localized("Done today", locale)
        }
        if isNeglected(task), let days = daysSinceLastDone(task) {
            return localized("\(days) days since last time", locale)
        }
        return TaskSummary(task: task, completions: completions, context: context).status
    }

    private func daysSinceLastDone(_ task: TonyTask) -> Int? {
        let calendar = context.calendar
        let lastDone = (planned?.completions ?? [])
            .filter { $0.taskID == task.id && $0.stepID == nil && $0.outcome == .done }
            .map(\.date)
            .max()
        return lastDone.flatMap {
            calendar.dateComponents([.day], from: calendar.startOfDay(for: $0), to: calendar.startOfDay(for: context.now)).day
        }
    }
}
