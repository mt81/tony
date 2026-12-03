import Foundation
import TonyCore
import TonyUIModels

/// The days after today: each one's meetings and tasks.
@MainActor
struct TodayNextDays {
    typealias Entry = TodayViewModel.TimelineEntry

    private let planned: PlannedDay
    private let wording: TodayWording
    private let context: PresentationContext
    private let store: TodayStore
    private let locale: Locale
    /// Until yesterday's list is answered there is no plan of today to save a change into.
    private let isEditable: Bool

    /// Each later day of the week: its meetings and its tasks, each task once at its time, in time order. Its tasks move
    /// like today's, and go to their next good day with Not that day, unless they have a deadline.
    static func days(_ state: TodayState, context: PresentationContext, store: TodayStore) -> [TodayViewModel.NextDay] {
        guard let planned = state.planned else { return [] }
        let wording = TodayWording(planned: planned, userName: state.userName, context: context)
        let nextDays = TodayNextDays(planned: planned, wording: wording, context: context, store: store)
        return planned.week.days.dropFirst().map(nextDays.day)
    }

    private init(planned: PlannedDay, wording: TodayWording, context: PresentationContext, store: TodayStore) {
        self.planned = planned
        self.wording = wording
        self.context = context
        self.store = store
        locale = context.locale
        isEditable = planned.unchecked.isEmpty
    }

    private func day(_ day: WeekPlan.Day) -> TodayViewModel.NextDay {
        let id = "day-\(day.date.timeIntervalSinceReferenceDate)"
        let placed = eventEntries(on: day, idPrefix: id) + taskEntries(of: day, idPrefix: id)
        var entries = placed.enumerated()
            .sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }
            .map(\.element.entry)
        if entries.isEmpty {
            let nothing = AgendaItemDataModel.nothingPlanned(title: localized("Nothing planned", locale), detail: localized("Rest day", locale))
            entries = [Entry(id: "\(id)-nothing", item: nothing)]
        }
        return TodayViewModel.NextDay(id: id, date: context.agendaDate(day.date), entries: entries)
    }

    private func eventEntries(on day: WeekPlan.Day, idPrefix: String) -> [(start: Date, entry: Entry)] {
        planned.events.enumerated().compactMap { index, event in
            guard context.calendar.isDate(event.interval.start, inSameDayAs: day.date) else { return nil }
            let item = AgendaItemDataModel.event(
                .init(title: wording.eventTitle(event), time: context.times(of: event), colour: event.calendarColour.map(CalendarColour.init))
            )
            return (event.interval.start, Entry(id: "\(idPrefix)-event-\(index)", item: item, startAfter: event.interval.end))
        }
    }

    private func taskEntries(of day: WeekPlan.Day, idPrefix: String) -> [(start: Date, entry: Entry)] {
        var seen: Set<UUID> = []
        return day.plan.items.compactMap { item in
            guard seen.insert(item.taskID).inserted, let task = planned.tasks.first(where: { $0.id == item.taskID }) else { return nil }
            let end = day.plan.end(ofTask: task.id) ?? item.interval.end
            let entry = Entry(
                id: "\(idPrefix)-\(item.stepID.uuidString)",
                item: .task(taskItem(item, of: task)),
                step: isEditable ? item : nil,
                startAfter: end
            )
            return (item.interval.start, entry)
        }
    }

    private func taskItem(_ item: DayPlan.Item, of task: TonyTask) -> AgendaItemDataModel.TaskItem {
        let moves = store.moveButtons(for: item, locale: locale)
        return AgendaItemDataModel.TaskItem(
            title: task.name,
            time: item.interval.start.formatted(context.timeStyle),
            colour: task.areaColour(among: planned.tasks),
            actions: isEditable && task.canBeRefused ? [notThatDay(item)] : [],
            accessibilityIdentifier: "later-item-\(task.name)",
            moveEarlier: isEditable ? moves.earlier : nil,
            moveLater: isEditable ? moves.later : nil
        )
    }

    private func notThatDay(_ item: DayPlan.Item) -> ButtonDataModel {
        ButtonDataModel(
            title: localized("Not that day", locale),
            accessibilityIdentifier: "later-notThatDay",
            action: Action(id: "not_that_day", parameters: item) { [store] item, _ in store.perform { await $0.notThatDay(item) } }
        )
    }
}
