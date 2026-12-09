import Foundation
import TonyCore
import TonyUIModels

/// The sheet that adds an existing task to today.
@MainActor
struct TodayAddExisting {
    private let search: String
    private let planned: PlannedDay?
    private let context: PresentationContext
    private let store: TodayStore
    private let locale: Locale

    /// The tasks not planned today first, each with the next day it is planned on, then those already today, with their time.
    static func sheet(_ state: TodayState, context: PresentationContext, store: TodayStore) -> AddToTodayDataModel? {
        guard let search = state.addingSearch else { return nil }
        return TodayAddExisting(search: search, planned: state.planned, context: context, store: store).sheet()
    }

    private init(search: String, planned: PlannedDay?, context: PresentationContext, store: TodayStore) {
        self.search = search
        self.planned = planned
        self.context = context
        self.store = store
        locale = context.locale
    }

    private func sheet() -> AddToTodayDataModel {
        let sections = [
            TaskPickSectionDataModel(id: "notToday", title: localized("Not planned today", locale), rows: notTodayRows()),
            TaskPickSectionDataModel(id: "today", title: localized("Already today", locale), rows: todayRows())
        ]
        return AddToTodayDataModel(
            title: localized("Add to today", locale),
            search: TextFieldDataModel(
                title: localized("Search", locale),
                text: search,
                prompt: localized("Search", locale),
                accessibilityIdentifier: "addToTodaySearch",
                onChange: Action(id: "search_existing") { [store] text in store.searchExisting(text) }
            ),
            sections: sections.filter { !$0.rows.isEmpty },
            close: ButtonDataModel(
                title: localized("Close", locale),
                systemImage: "xmark",
                accessibilityIdentifier: "closeAddToToday",
                action: Action(id: "close_add_existing") { [store] _ in store.closeAddExisting() }
            )
        )
    }

    private var matchingTasks: [TonyTask] {
        (planned?.tasks ?? [])
            .filter { search.isEmpty || $0.name.range(of: search, options: [.caseInsensitive, .diacriticInsensitive], locale: locale) != nil }
            .sorted { $0.rank < $1.rank }
    }

    private func notTodayRows() -> [TaskPickRowDataModel] {
        let todayItems = planned?.plan.undone ?? []
        let laterDays = planned?.week.days.dropFirst() ?? []
        let weekday = Date.FormatStyle(timeZone: context.calendar.timeZone).weekday(.wide).locale(locale)
        return matchingTasks.filter { task in !todayItems.contains { $0.taskID == task.id } }.map { task in
            let nextDay = laterDays.first { $0.plan.undone.contains { $0.taskID == task.id } }
            return row(task, chip: nextDay.map { $0.date.formatted(weekday) })
        }
    }

    private func todayRows() -> [TaskPickRowDataModel] {
        let todayItems = planned?.plan.undone ?? []
        return matchingTasks.compactMap { task in
            todayItems.first { $0.taskID == task.id }.map { row(task, chip: $0.interval.start.formatted(context.timeStyle)) }
        }
    }

    private func row(_ task: TonyTask, chip: String?) -> TaskPickRowDataModel {
        TaskPickRowDataModel(
            id: task.id,
            icon: task.icon,
            title: task.name,
            subtitle: TaskSummary(task: task, history: planned.map { TaskHistory(log: $0.log, scheduled: $0.scheduled) } ?? TaskHistory(log: [], scheduled: []), context: context).subtitle,
            chip: chip.map { ChipDataModel(title: $0) },
            pick: ButtonDataModel(
                title: localized("Add \(task.name) to today", locale),
                accessibilityIdentifier: "addToToday-\(task.name)",
                action: Action(id: "pick_existing", parameters: task.id) { [store] taskID, _ in store.pickExisting(taskID) }
            )
        )
    }
}
