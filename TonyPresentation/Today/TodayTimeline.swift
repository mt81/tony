import Foundation
import TonyCore
import TonyUIModels

/// Today's day as a timeline: what is done or over, the tasks whose time has passed, now, the tasks to do and the meetings to come, in time order.
@MainActor
struct TodayTimeline {
    typealias Entry = TodayViewModel.TimelineEntry

    /// Entries at the same time: what is past, then what waits, then now, then the rest.
    private enum Rank: Int, Comparable {
        case past, waiting, now, upcoming

        static func < (lhs: Rank, rhs: Rank) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    private struct Placed {
        let start: Date
        let rank: Rank
        let entry: Entry
    }

    private let planned: PlannedDay
    private let wording: TodayWording
    private let context: PresentationContext
    private let store: TodayStore
    private let locale: Locale
    private let nowItemID: UUID?
    private let events: [CalendarEvent]
    /// Tasks whose time has passed wait, without a time, just before now.
    private let waitingStart: Date

    /// Empty while yesterday's list waits.
    static func entries(_ state: TodayState, context: PresentationContext, store: TodayStore) -> [Entry] {
        let wording = TodayWording(planned: state.planned, userName: state.userName, context: context)
        guard let planned = state.planned, wording.unchecked.isEmpty else { return [] }
        return TodayTimeline(planned: planned, wording: wording, context: context, store: store).entries()
    }

    private init(planned: PlannedDay, wording: TodayWording, context: PresentationContext, store: TodayStore) {
        self.planned = planned
        self.wording = wording
        self.context = context
        self.store = store
        locale = context.locale
        nowItemID = wording.nowItem?.id
        events = wording.todaysEvents
        waitingStart = min(context.now, wording.nowItem?.interval.start ?? context.now)
    }

    private func entries() -> [Entry] {
        let placed = doneEntries() + eventEntries() + restEntries() + taskEntries() + chargeEntries() + nowEntries()
        // Ties keep the order added in: the waiting tasks stay in their planned order.
        return placed.enumerated()
            .sorted { ($0.element.start, $0.element.rank, $0.offset) < ($1.element.start, $1.element.rank, $1.offset) }
            .map(\.element.entry)
    }

    /// Steps done today, where they were checked.
    private func doneEntries() -> [Placed] {
        planned.stepsDone(on: context.now, calendar: context.calendar).compactMap { completion in
            guard
                let task = planned.tasks.first(where: { $0.id == completion.taskID }),
                let step = task.steps.first(where: { $0.id == completion.stepID })
            else { return nil }
            let time = completion.date.formatted(context.timeStyle)
            let title = wording.title(of: step, in: task)
            let done = AgendaItemDataModel.DoneItem(
                title: title,
                accessibilityLabel: localized("\(time), \(title), done", locale),
                uncheck: ButtonDataModel(
                    title: localized("Mark \(title) as not done", locale),
                    accessibilityIdentifier: "today-uncheck-\(title)",
                    action: Action(id: "uncheck", parameters: completion) { [store] completion, _ in Task { await store.uncheck(completion) } }
                )
            )
            let entry = Entry(id: "done-\(completion.id.uuidString)", item: .done(done), startAfter: context.now)
            return Placed(start: completion.date, rank: .past, entry: entry)
        }
    }

    /// Each meeting with its times; those over are dimmed and say so.
    private func eventEntries() -> [Placed] {
        events.map { event in
            let title = wording.eventTitle(event)
            let isOver = event.interval.end <= context.now
            let start = event.interval.start.formatted(context.timeStyle)
            let charge = store.flags.showsCharge ? planned.forecast?.charge(at: event.interval.start).map(context.percent) : nil
            let item = AgendaItemDataModel.EventItem(
                title: title,
                time: ([context.times(of: event)] + [charge].compactMap(\.self)).joined(separator: " · "),
                colour: event.calendarColour.map(CalendarColour.init),
                isOver: isOver,
                accessibilityLabel: isOver ? localized("\(start), \(title), over", locale) : nil
            )
            let id = "event-\(event.interval.start.timeIntervalSinceReferenceDate)-\(title)"
            let entry = Entry(id: id, item: .event(item), startAfter: isOver ? context.now : event.interval.end)
            return Placed(start: event.interval.start, rank: isOver ? .past : .upcoming, entry: entry)
        }
    }

    /// The rest question where the nap would go, just before its step.
    private func restEntries() -> [Placed] {
        planned.plan.rests.compactMap { rest in
            guard
                let item = planned.plan.items.first(where: { $0.stepID == rest.beforeStepID }),
                let task = wording.task(of: item),
                let step = task.steps.first(where: { $0.id == item.stepID })
            else { return nil }
            let question = QuestionDataModel(
                text: localized("A \(Int(rest.interval.duration / 60)) min nap before \(wording.title(of: step, in: task))? Tony thinks it will feel easier after.", locale),
                answer: ButtonDataModel(
                    title: localized("Add", locale),
                    accessibilityIdentifier: "addRest",
                    action: Action(id: "accept_rest", parameters: rest) { [store] rest, _ in store.perform { await $0.acceptRest(rest) } }
                ),
                dismiss: ButtonDataModel(
                    title: localized("Dismiss", locale),
                    accessibilityIdentifier: "closeRest",
                    action: Action(id: "dismiss_rest", parameters: rest) { [store] rest, _ in store.perform { await $0.dismissRest(rest) } }
                )
            )
            let entry = Entry(id: "rest-\(rest.beforeStepID.uuidString)", item: .question(question), startAfter: rest.interval.end)
            return Placed(start: rest.interval.start, rank: .upcoming, entry: entry)
        }
    }

    private func taskEntries() -> [Placed] {
        let firstItemID = planned.plan.nextItem(at: context.now)?.id
        return planned.plan.items.compactMap { item in
            guard let task = wording.task(of: item), let step = task.steps.first(where: { $0.id == item.stepID }) else { return nil }
            let hasPassed = planned.plan.hasPassed(item, at: context.now)
            let taskItem = taskItem(item, of: task, step: step, hasPassed: hasPassed, isFirst: item.id == firstItemID)
            let entry = Entry(id: item.stepID.uuidString, item: .task(taskItem), step: item, startAfter: item.interval.end)
            return hasPassed ? Placed(start: waitingStart, rank: .waiting, entry: entry) : Placed(start: item.interval.start, rank: .upcoming, entry: entry)
        }
    }

    private func taskItem(_ item: DayPlan.Item, of task: TonyTask, step: Subtask, hasPassed: Bool, isFirst: Bool) -> AgendaItemDataModel.TaskItem {
        let title = wording.title(of: step, in: task)
        var time = item.interval.start.formatted(context.timeStyle)
        if store.flags.showsCharge, let charge = item.charge {
            time += " · " + context.percent(charge)
        }
        let moves = store.moveButtons(for: item, locale: locale)
        return AgendaItemDataModel.TaskItem(
            title: title,
            time: hasPassed ? nil : time,
            reason: wording.caption(for: task),
            colour: task.areaColour(among: planned.tasks),
            state: state(of: item, task: task),
            check: ButtonDataModel(
                title: localized("Mark \(title) as done", locale),
                accessibilityIdentifier: "today-check-\(title)",
                action: Action(id: "check", parameters: item) { [store] item, _ in Task { await store.check(item) } }
            ),
            actions: isFirst ? firstItemActions(item, of: task) : [],
            accessibilityIdentifier: "today-item-\(title)",
            moveEarlier: moves.earlier,
            moveLater: moves.later
        )
    }

    private func state(of item: DayPlan.Item, task: TonyTask) -> AgendaItemDataModel.TaskItem.State {
        if item.id == nowItemID { return .now }
        if planned.plan.isWaiting(item, in: task) { return .waiting }
        return wording.isNeglected(task) ? .neglected : .planned
    }

    /// The next task can wait, or be refused when it may be.
    private func firstItemActions(_ item: DayPlan.Item, of task: TonyTask) -> [ButtonDataModel] {
        var actions = [
            ButtonDataModel(
                title: localized("Later", locale),
                accessibilityIdentifier: "today-later",
                action: Action(id: "postpone", parameters: item) { [store] item, _ in Task { await store.postpone(item) } }
            )
        ]
        if task.canBeRefused {
            actions.append(
                ButtonDataModel(
                    title: localized("Not today", locale),
                    accessibilityIdentifier: "today-notToday",
                    action: Action(id: "refuse", parameters: item) { [store] item, _ in Task { await store.refuse(item) } }
                )
            )
        }
        return actions
    }

    /// Debug builds: the forecast charge every 4 waking hours, where nothing starts in the 4 hours after.
    private func chargeEntries() -> [Placed] {
        guard store.flags.showsCharge, let forecast = planned.forecast else { return [] }
        let day = context.calendar.startOfDay(for: context.now)
        let starts = planned.plan.items.map(\.interval.start) + events.map(\.interval.start)
        return stride(from: 0, to: 24, by: 4).compactMap { hour in
            guard
                let date = context.calendar.date(byAdding: .hour, value: hour, to: day),
                let charge = forecast.charge(at: date),
                !starts.contains(where: { DateInterval(start: date, duration: 4 * 3600).contains($0) })
            else { return nil }
            let minute = Int(date.timeIntervalSince(forecast.start) / 60)
            guard !(forecast.asleep.indices.contains(minute) && forecast.asleep[minute]) else { return nil }
            let item = AgendaItemDataModel.charge(time: date.formatted(context.timeStyle), value: context.percent(charge))
            return Placed(start: date, rank: .upcoming, entry: Entry(id: "charge-\(hour)", item: item, startAfter: date))
        }
    }

    private func nowEntries() -> [Placed] {
        guard nowItemID == nil else { return [] }
        let entry = Entry(id: "now", item: .now(text: localized("Now", locale)), startAfter: context.now)
        return [Placed(start: context.now, rank: .now, entry: entry)]
    }
}
