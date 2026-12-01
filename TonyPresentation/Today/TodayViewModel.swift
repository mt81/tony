import Foundation
import MemberwiseInit
import TonyCore
import TonyUIModels

/// What the Today tab shows, read from its store: Tony, the briefing, the day as a timeline, and the tiles.
/// Each value comes from a reducer that takes the whole state, so a view redraws only when what it reads changes.
@MainActor
public struct TodayViewModel {
    @MemberwiseInit
    public struct TimelineEntry: Identifiable, Equatable {
        public var id: String
        public var item: TimelineItemDataModel
        /// The planned step a task entry shows; only those move.
        var step: DayPlan.Item? = nil
        /// When a task moved just below this entry starts; nil keeps it where it is.
        var startAfter: Date? = nil

        public var isMovable: Bool { step != nil }
    }

    @MemberwiseInit(.public)
    public struct IdentifiedTile: Identifiable, Hashable, Sendable {
        public var id: UUID
        public var tile: TileDataModel
    }

    private let store: TodayStore
    private let context: PresentationContext

    public init(store: TodayStore, context: PresentationContext) {
        self.store = store
        self.context = context
    }

    public var date: String { Self.date(store.state, context: context) }
    /// The kind of day, its word emphasised: "A *light* day, Matteo".
    public var headline: AttributedString { Self.headline(store.state, context: context) }
    /// What Tony says about the day.
    public var briefing: AttributedString { Self.briefing(store.state, context: context) }
    /// Debug builds: one line for each task not on today, with why. English, not translated.
    public var whyNotToday: [String] { Self.whyNotToday(store.state, context: context, flags: store.flags) }
    /// Skip today and Keep today lighter.
    public var dayMenu: MenuDataModel { Self.dayMenu(store.state, context: context, store: store) }
    /// Says which day mode is on, with Undo; nil when none is.
    public var modeLine: NoticeLineDataModel? { Self.modeLine(store.state, context: context, store: store) }
    /// Asks for the calendar while Tony cannot read it; nil once he can.
    public var calendar: CalendarCardDataModel? { Self.calendar(store.state, context: context, store: store) }
    /// Yesterday's tasks to tick; while they wait, there is no timeline.
    public var yesterday: YesterdayCardDataModel? { Self.yesterday(store.state, context: context, store: store) }
    public var timelineTitle: String { localized("Your day", context.locale) }
    public var timeline: [TimelineEntry] { Self.timeline(store.state, context: context, store: store) }
    /// A task dragged in the timeline starts right after the entry above its new place, or now at the top.
    public var move: any Executable<Move> {
        Action(id: "move_in_timeline") { [store, context] move in
            let timeline = Self.timeline(store.state, context: context, store: store)
            guard
                let source = move.source.first,
                timeline.indices.contains(source),
                move.destination <= timeline.count,
                let step = timeline[source].step
            else { return }
            var others = timeline
            others.remove(at: source)
            let place = move.destination > source ? move.destination - 1 : move.destination
            let start = place == 0 ? context.now : others[place - 1].startAfter
            guard let start else { return }
            store.perform { await $0.move(step, to: start) }
        }
    }
    public var nextDaysTitle: String { localized("Next days", context.locale) }
    /// The 6 days after today, each with its tasks; empty while yesterday's list waits.
    public var nextDays: [TimelineEntry] { Self.nextDays(store.state, context: context) }
    public var tilesTitle: String { localized("How things are", context.locale) }
    public var tiles: [IdentifiedTile] { Self.tiles(store.state, context: context) }
    /// The task form, while a task is being added.
    public var editor: TaskEditorDataModel? { Self.editor(store.state, context: context, store: store) }
    public var alert: AlertDataModel? { Self.alert(store.state, context: context, store: store) }
    /// The + : a new task, or an existing one added to today.
    public var add: FloatingMenuDataModel { Self.add(store.state, context: context, store: store) }
    /// The sheet that adds an existing task to today, while it is open.
    public var addExisting: AddToTodayDataModel? { Self.addExisting(store.state, context: context, store: store) }

    public var dismissEditor: any Executable<Void> {
        Action(id: "cancel_editing") { [store] _ in store.cancelEditing() }
    }

    public func load() async {
        await store.load()
    }

    // MARK: Reducers

    static func date(_ state: TodayState, context: PresentationContext) -> String {
        context.now.formatted(context.dayStyle)
    }

    static func headline(_ state: TodayState, context: PresentationContext) -> AttributedString {
        wording(state, context: context).headline
    }

    /// The model's wording, its Markdown styled, while it words the plan on screen; otherwise the template.
    static func briefing(_ state: TodayState, context: PresentationContext) -> AttributedString {
        guard let worded = state.briefing, worded.plan == state.planned?.plan else {
            return AttributedString(wording(state, context: context).briefing)
        }
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: worded.text, options: options)) ?? AttributedString(worded.text)
    }

    static func whyNotToday(_ state: TodayState, context: PresentationContext, flags: FeatureFlags) -> [String] {
        guard flags.showsCharge, let planned = state.planned else { return [] }
        let percent = { (charge: Double?) in charge.map { "\(Int($0.rounded()))%" } ?? "–" }
        let limits = "needs \(percent(planned.minimumCharge)) all day and \(percent(planned.minimumBedtimeCharge)) at bedtime"
        return planned.tasks.compactMap { task in
            guard let check = planned.checks[task.id] else { return nil }
            let reason: String
            switch check {
            case .planned: return nil
            case .doneToday: reason = "done today"
            case .refusedToday: reason = "you said Not today"
            case .notDue: reason = "not due today"
            case .noBlock: reason = "a step fits no part of the day (place, window or weather)"
            case .noRoom: reason = "no free time left where it fits"
            case .fits(let start, let lowest, let atBedtime):
                reason = "would fit at \(start.formatted(context.timeStyle)) (lowest \(percent(lowest)), bedtime \(percent(atBedtime))) but the saved plan left it out"
            case .overBudget(let start, let lowest, let atBedtime):
                reason = "at \(start.formatted(context.timeStyle)) it would leave lowest \(percent(lowest)), bedtime \(percent(atBedtime)); \(limits)"
            }
            return "\(task.name): \(reason)"
        }
    }

    /// Each mode turns on, in place of the other; the one on is checked and turns off.
    static func dayMenu(_ state: TodayState, context: PresentationContext, store: TodayStore) -> MenuDataModel {
        let locale = context.locale
        let current = state.planned?.mode
        let isPlanned = state.planned.map { $0.unchecked.isEmpty } ?? false
        func item(_ mode: DayMode, title: String, systemImage: String) -> MenuDataModel.Item {
            let isChecked = current == mode
            return MenuDataModel.Item(
                button: ButtonDataModel(
                    title: title,
                    systemImage: systemImage,
                    isEnabled: isPlanned,
                    accessibilityIdentifier: "dayMode-\(mode.rawValue)",
                    action: setMode(isChecked ? nil : mode, store: store)
                ),
                isChecked: isChecked
            )
        }
        return MenuDataModel(
            title: localized("Day options", locale),
            systemImage: "ellipsis",
            items: [
                item(.skip, title: localized("Skip today", locale), systemImage: "pause"),
                item(.lighter, title: localized("Keep today lighter", locale), systemImage: "circle.lefthalf.filled"),
            ],
            accessibilityIdentifier: "dayMenu"
        )
    }

    static func modeLine(_ state: TodayState, context: PresentationContext, store: TodayStore) -> NoticeLineDataModel? {
        guard let mode = state.planned?.mode else { return nil }
        let locale = context.locale
        let text =
            switch mode {
            case .skip: localized("Skip today is on.", locale)
            case .lighter: localized("Keep today lighter is on.", locale)
            }
        return NoticeLineDataModel(
            text: text,
            undo: ButtonDataModel(title: localized("Undo", locale), accessibilityIdentifier: "undoDayMode", action: setMode(nil, store: store))
        )
    }

    private static func setMode(_ mode: DayMode?, store: TodayStore) -> some Executable<Void> {
        Action(id: "set_mode", parameters: mode) { mode, _ in store.perform { await $0.setMode(mode) } }
    }

    static func calendar(_ state: TodayState, context: PresentationContext, store: TodayStore) -> CalendarCardDataModel? {
        guard let access = state.calendarAccess, access != .granted else { return nil }
        let locale = context.locale
        return CalendarCardDataModel(
            title: localized("Calendar", locale),
            text: localized("Tony doesn’t see your calendar yet, so he can’t plan around your meetings.", locale),
            allow: ButtonDataModel(
                title: localized("Plan around my events", locale),
                accessibilityIdentifier: "planAroundEvents",
                action: Action(id: "plan_around_events") { _ in Task { await store.planAroundEvents() } }
            )
        )
    }

    /// What is done or over, the tasks whose time has passed, now, the tasks to do and the meetings to come, in time order. Empty while yesterday's list waits.
    static func timeline(_ state: TodayState, context: PresentationContext, store: TodayStore) -> [TimelineEntry] {
        let locale = context.locale
        let wording = wording(state, context: context)
        guard let planned = state.planned, wording.unchecked.isEmpty else { return [] }
        let items = planned.plan.items
        let firstItemID = items.first { $0.interval.end > context.now }?.id
        let nowItemID = wording.nowItem?.id
        // Tasks whose time has passed wait, without a time, just before now.
        let waiting = min(context.now, wording.nowItem?.interval.start ?? context.now)

        /// Entries at the same time: what is past, then what waits, then now, then the rest.
        var entries: [(start: Date, order: Int, entry: TimelineEntry)] = []

        // Steps done today, where they were checked.
        let doneToday = planned.completions.filter {
            $0.outcome == .done && $0.stepID != nil && context.calendar.isDate($0.date, inSameDayAs: context.now)
        }
        for completion in doneToday {
            guard
                let task = planned.tasks.first(where: { $0.id == completion.taskID }),
                let step = task.steps.first(where: { $0.id == completion.stepID })
            else { continue }
            let time = completion.date.formatted(context.timeStyle)
            let title = wording.title(of: step, in: task)
            let past = TimelineItemDataModel.PastItem(time: time, title: title, accessibilityLabel: localized("\(time), \(title), done", locale))
            entries.append((completion.date, 0, TimelineEntry(id: "done-\(completion.id.uuidString)", item: .past(past), startAfter: context.now)))
        }

        // Meetings over, one by one; meetings to come, those in a row together.
        let events = planned.events
        for event in events where event.interval.end <= context.now {
            let time = event.interval.start.formatted(context.timeStyle)
            let title = wording.eventTitle(event)
            let past = TimelineItemDataModel.PastItem(time: time, title: title, accessibilityLabel: localized("\(time), \(title), over", locale))
            entries.append((event.interval.start, 0, TimelineEntry(id: "event-\(event.interval.start.timeIntervalSinceReferenceDate)-\(title)", item: .past(past), startAfter: context.now)))
        }
        var groups: [[CalendarEvent]] = []
        for event in events where event.interval.end > context.now {
            if let last = groups.last, let end = last.map(\.interval.end).max(), event.interval.start <= end {
                groups[groups.count - 1].append(event)
            } else {
                groups.append([event])
            }
        }
        for group in groups {
            guard let start = group.first?.interval.start, let end = group.map(\.interval.end).max() else { continue }
            let (title, detail) = wording.meetings(group)
            let item = TimelineItemDataModel.meetings(time: start.formatted(context.timeStyle), title: title, detail: detail)
            entries.append((start, 3, TimelineEntry(id: "meetings-\(start.timeIntervalSinceReferenceDate)", item: item, startAfter: end)))
        }

        // The rest question where the nap would go, just before its step.
        for rest in planned.plan.rests {
            guard
                let item = items.first(where: { $0.stepID == rest.beforeStepID }),
                let task = wording.task(of: item),
                let step = task.steps.first(where: { $0.id == item.stepID })
            else { continue }
            let question = TimelineItemDataModel.Question(
                text: localized("A \(Int(rest.interval.duration / 60)) min nap before \(wording.title(of: step, in: task))? Tony thinks it will feel easier after.", locale),
                answer: ButtonDataModel(
                    title: localized("Add", locale),
                    accessibilityIdentifier: "addRest",
                    action: Action(id: "accept_rest", parameters: rest) { rest, _ in store.perform { await $0.acceptRest(rest) } }
                ),
                close: ButtonDataModel(
                    title: localized("Close", locale),
                    systemImage: "xmark",
                    accessibilityIdentifier: "closeRest",
                    action: Action(id: "dismiss_rest", parameters: rest) { rest, _ in store.perform { await $0.dismissRest(rest) } }
                )
            )
            let entry = TimelineEntry(id: "rest-\(rest.beforeStepID.uuidString)", item: .question(question), startAfter: rest.interval.end)
            entries.append((rest.interval.start, 3, entry))
        }

        for item in items {
            guard let task = wording.task(of: item), let step = task.steps.first(where: { $0.id == item.stepID }) else { continue }
            let title = wording.title(of: step, in: task)
            var actions: [ButtonDataModel] = []
            if item.id == firstItemID {
                actions.append(
                    ButtonDataModel(
                        title: localized("Later", locale),
                        accessibilityIdentifier: "today-later",
                        action: Action(id: "postpone", parameters: item) { item, _ in Task { await store.postpone(item) } }
                    )
                )
                if task.mustHappenBy == nil {
                    actions.append(
                        ButtonDataModel(
                            title: localized("Not today", locale),
                            accessibilityIdentifier: "today-notToday",
                            action: Action(id: "refuse", parameters: item) { item, _ in Task { await store.refuse(item) } }
                        )
                    )
                }
            }
            let hasPassed = item.interval.start < context.now && item.id != nowItemID
            var time = item.interval.start.formatted(context.timeStyle)
            if store.flags.showsCharge, let charge = item.charge {
                time += " · " + (charge / 100).formatted(.percent.precision(.fractionLength(0)).locale(locale))
            }
            let taskItem = TimelineItemDataModel.TaskItem(
                icon: task.icon,
                time: hasPassed ? nil : time,
                title: title,
                reason: wording.reason(for: item, step: step, task: task),
                actions: actions,
                check: ButtonDataModel(
                    title: localized("Mark \(title) as done", locale),
                    accessibilityIdentifier: "today-check-\(title)",
                    action: Action(id: "check", parameters: item) { item, _ in Task { await store.check(item) } }
                ),
                isNeglected: wording.isNeglected(task),
                now: item.id == nowItemID ? localized("\(time) · a good moment to start", locale) : nil,
                accessibilityIdentifier: "today-item-\(title)",
                moveEarlier: ButtonDataModel(
                    title: localized("Move earlier", locale),
                    action: Action(id: "move_earlier", parameters: item) { item, _ in store.perform { await $0.moveEarlier(item) } }
                ),
                moveLater: ButtonDataModel(
                    title: localized("Move later", locale),
                    action: Action(id: "move_later", parameters: item) { item, _ in store.perform { await $0.moveLater(item) } }
                )
            )
            let entry = TimelineEntry(id: item.stepID.uuidString, item: .task(taskItem, isLast: false), step: item, startAfter: item.interval.end)
            entries.append(hasPassed ? (waiting, 1, entry) : (item.interval.start, 3, entry))
        }
        // Debug builds: the forecast charge at each waking hour.
        if store.flags.showsCharge, let forecast = planned.forecast {
            let day = context.calendar.startOfDay(for: context.now)
            for hour in 0..<24 {
                guard let date = context.calendar.date(byAdding: .hour, value: hour, to: day), let charge = forecast.charge(at: date) else { continue }
                let minute = Int(date.timeIntervalSince(forecast.start) / 60)
                guard !(forecast.asleep.indices.contains(minute) && forecast.asleep[minute]) else { continue }
                let value = (charge / 100).formatted(.percent.precision(.fractionLength(0)).locale(locale))
                entries.append((date, 3, TimelineEntry(id: "charge-\(hour)", item: .charge(time: date.formatted(context.timeStyle), value: value), startAfter: date)))
            }
        }
        if nowItemID == nil {
            entries.append((context.now, 2, TimelineEntry(id: "now", item: .now(text: localized("Now", locale)), startAfter: context.now)))
        }

        // Ties keep the order added in: the waiting tasks stay in their planned order.
        var timeline = entries.enumerated()
            .sorted { ($0.element.start, $0.element.order, $0.offset) < ($1.element.start, $1.element.order, $1.offset) }
            .map(\.element.entry)
        if let last = timeline.indices.last, case .task(let item, _) = timeline[last].item {
            timeline[last].item = .task(item, isLast: true)
        }
        return timeline
    }

    static func nextDays(_ state: TodayState, context: PresentationContext) -> [TimelineEntry] {
        guard let planned = state.planned, planned.unchecked.isEmpty else { return [] }
        let locale = context.locale
        let days = Array(planned.week.days.dropFirst())
        return days.enumerated().map { index, day in
            var names: [String] = []
            for item in day.plan.items {
                if let task = planned.tasks.first(where: { $0.id == item.taskID }), !names.contains(task.name) {
                    names.append(task.name)
                }
            }
            let time = day.date.formatted(Date.FormatStyle(timeZone: context.calendar.timeZone).weekday(.wide).locale(locale))
            let title = names.isEmpty ? localized("Nothing planned", locale) : names.joined(separator: " · ")
            return TimelineEntry(id: "day-\(day.date.timeIntervalSinceReferenceDate)", item: .day(time: time, title: title, isLast: index == days.count - 1))
        }
    }

    /// Yesterday's tasks to tick before today is planned; nil once there are none.
    static func yesterday(_ state: TodayState, context: PresentationContext, store: TodayStore) -> YesterdayCardDataModel? {
        let unchecked = state.planned?.unchecked ?? []
        guard !unchecked.isEmpty else { return nil }
        let locale = context.locale
        return YesterdayCardDataModel(
            title: localized("Yesterday", locale),
            text: localized("Tick what got done.", locale),
            items: unchecked.map { task in
                ToggleDataModel(
                    id: task.id.uuidString,
                    title: task.name,
                    isOn: state.ticked.contains(task.id),
                    onChange: Action(id: "tick_yesterday", parameters: task.id) { taskID, isDone in store.tickYesterday(taskID, isDone: isDone) }
                )
            },
            plan: ButtonDataModel(
                title: localized("Plan today", locale),
                accessibilityIdentifier: "planToday",
                action: Action(id: "plan_today") { _ in Task { await store.planToday() } }
            )
        )
    }

    static func tiles(_ state: TodayState, context: PresentationContext) -> [IdentifiedTile] {
        let wording = wording(state, context: context)
        let colours = TileDataModel.Colour.allCases
        return (state.planned?.tasks ?? [])
            .sorted { $0.rank < $1.rank }
            .enumerated()
            .map { index, task in (task: task, colour: colours[index % colours.count], isNeglected: wording.isNeglected(task)) }
            .sorted { ($0.isNeglected ? 0 : 1, $0.task.rank) < ($1.isNeglected ? 0 : 1, $1.task.rank) }
            .prefix(6)
            .map { task, colour, isNeglected in
                IdentifiedTile(
                    id: task.id,
                    tile: TileDataModel(icon: task.icon, title: task.name, detail: wording.tileDetail(for: task), colour: colour, isNeglected: isNeglected)
                )
            }
    }

    static func editor(_ state: TodayState, context: PresentationContext, store: TodayStore) -> TaskEditorDataModel? {
        state.editor.map { editor in
            TaskEditor.dataModel(
                for: editor,
                context: context,
                edit: { store.edit($0) },
                cancel: Action(id: "cancel_editing") { _ in store.cancelEditing() },
                save: Action(id: "save_task") { _ in Task { await store.saveEditor() } },
                delete: Action(id: "nothing") { _ in }
            )
        }
    }

    /// A failure, otherwise the question whether the task just added is already done.
    static func alert(_ state: TodayState, context: PresentationContext, store: TodayStore) -> AlertDataModel? {
        guard let failure = state.failure else { return alreadyDone(state, context: context, store: store) }
        let locale = context.locale
        let title =
            switch failure {
            case .answer: localized("Your answer could not be saved", locale)
            case .task: localized("Your tasks could not be saved", locale)
            }
        return AlertDataModel(
            title: title,
            dismiss: ButtonDataModel(
                title: localized("OK", locale),
                action: Action(id: "dismiss_alert") { _ in store.dismissAlert() }
            )
        )
    }

    static func add(_ state: TodayState, context: PresentationContext, store: TodayStore) -> FloatingMenuDataModel {
        let locale = context.locale
        return FloatingMenuDataModel(
            title: localized("Add a task", locale),
            systemImage: "plus",
            items: [
                ButtonDataModel(
                    title: localized("New task", locale),
                    systemImage: "plus",
                    accessibilityIdentifier: "addNewTask",
                    action: Action(id: "new_task", parameters: context.now) { now, _ in store.startAdding(id: UUID(), stepID: UUID(), now: now) }
                ),
                ButtonDataModel(
                    title: localized("Add an existing task", locale),
                    systemImage: "list.bullet",
                    accessibilityIdentifier: "addExistingTask",
                    action: Action(id: "add_existing") { _ in store.openAddExisting() }
                ),
            ],
            accessibilityIdentifier: "addTask"
        )
    }

    /// Asks if the task just added is already done, while it is still in today's plan.
    private static func alreadyDone(_ state: TodayState, context: PresentationContext, store: TodayStore) -> AlertDataModel? {
        guard
            let taskID = state.addedTaskID,
            let planned = state.planned,
            let task = planned.tasks.first(where: { $0.id == taskID }),
            let item = planned.plan.items.first(where: { $0.taskID == taskID })
        else { return nil }
        let locale = context.locale
        let time = item.interval.start.formatted(context.timeStyle)
        return AlertDataModel(
            title: localized("Already done?", locale),
            message: localized("You added \(task.name) to today, at \(time). Did you already do it?", locale),
            actions: [
                ButtonDataModel(
                    title: localized("Done", locale),
                    accessibilityIdentifier: "alreadyDone",
                    action: Action(id: "already_done") { _ in store.answerAlreadyDone() }
                ),
            ],
            dismiss: ButtonDataModel(
                title: localized("Not yet", locale),
                accessibilityIdentifier: "notDoneYet",
                action: Action(id: "not_done_yet") { _ in store.closeAlreadyDone() }
            )
        )
    }

    /// The tasks not planned today first, each with the next day it is planned on, then those already today, with their time.
    static func addExisting(_ state: TodayState, context: PresentationContext, store: TodayStore) -> AddToTodayDataModel? {
        guard let search = state.addingSearch else { return nil }
        let locale = context.locale
        let planned = state.planned
        let todayItems = planned?.plan.items ?? []
        let laterDays = planned?.week.days.dropFirst() ?? []
        let tasks = (planned?.tasks ?? [])
            .filter { $0.kind != .rest }
            .filter { search.isEmpty || $0.name.range(of: search, options: [.caseInsensitive, .diacriticInsensitive], locale: locale) != nil }
            .sorted { $0.rank < $1.rank }

        func row(_ task: TonyTask, chip: String?) -> TaskPickRowDataModel {
            TaskPickRowDataModel(
                id: task.id,
                icon: task.icon,
                title: task.name,
                subtitle: TaskSummary(task: task, completions: planned?.completions ?? [], context: context).subtitle,
                chip: chip.map { ChipDataModel(title: $0) },
                pick: ButtonDataModel(
                    title: localized("Add \(task.name) to today", locale),
                    accessibilityIdentifier: "addToToday-\(task.name)",
                    action: Action(id: "pick_existing", parameters: task.id) { taskID, _ in store.pickExisting(taskID) }
                )
            )
        }
        let notToday = tasks.filter { task in !todayItems.contains { $0.taskID == task.id } }.map { task in
            let nextDay = laterDays.first { $0.plan.items.contains { $0.taskID == task.id } }
            return row(task, chip: nextDay.map { $0.date.formatted(Date.FormatStyle(timeZone: context.calendar.timeZone).weekday(.wide).locale(locale)) })
        }
        let today = tasks.compactMap { task in
            todayItems.first { $0.taskID == task.id }.map { row(task, chip: $0.interval.start.formatted(context.timeStyle)) }
        }
        let sections = [
            TaskPickSectionDataModel(id: "notToday", title: localized("Not planned today", locale), rows: notToday),
            TaskPickSectionDataModel(id: "today", title: localized("Already today", locale), rows: today),
        ]
        return AddToTodayDataModel(
            title: localized("Add to today", locale),
            search: TextFieldDataModel(
                title: localized("Search", locale),
                text: search,
                prompt: localized("Search", locale),
                accessibilityIdentifier: "addToTodaySearch",
                onChange: Action(id: "search_existing") { text in store.searchExisting(text) }
            ),
            sections: sections.filter { !$0.rows.isEmpty },
            close: ButtonDataModel(
                title: localized("Close", locale),
                systemImage: "xmark",
                accessibilityIdentifier: "closeAddToToday",
                action: Action(id: "close_add_existing") { _ in store.closeAddExisting() }
            )
        )
    }

    private static func wording(_ state: TodayState, context: PresentationContext) -> TodayWording {
        TodayWording(planned: state.planned, userName: state.userName, context: context)
    }
}
