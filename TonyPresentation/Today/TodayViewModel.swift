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
        public var item: AgendaItemDataModel
        /// The planned step a task entry shows; only those move.
        var step: DayPlan.Item? = nil
        /// When a task moved just below this entry starts; nil keeps it where it is.
        var startAfter: Date? = nil

        public var isMovable: Bool { step != nil }
    }

    /// A later day of the agenda: its date and its entries.
    public struct NextDay: Identifiable, Equatable {
        public var id: String
        public var date: AgendaDateDataModel
        /// When a task dropped at the top of the day starts.
        var top: Date
        public var entries: [TimelineEntry]

        public var items: [AgendaItemDataModel] { entries.map(\.item) }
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
    /// Debug builds: one line for each task not on today, with why, for the Debug tab. English, not translated.
    public var whyNotToday: [String] { Self.whyNotToday(store.state, context: context, flags: store.flags) }
    /// Debug builds: one line for each step on today, with why it is at its time, for the Debug tab. English, not translated.
    public var whyToday: [String] { Self.whyToday(store.state, context: context, flags: store.flags) }
    /// Skip today and Keep today lighter.
    public var dayMenu: MenuDataModel { Self.dayMenu(store.state, context: context, store: store) }
    /// Says which day mode is on, with Undo; nil when none is.
    public var modeLine: NoticeLineDataModel? { Self.modeLine(store.state, context: context, store: store) }
    /// Asks to connect the calendar while Tony cannot read it; nil once he can, and for the rest of a day it was dismissed.
    public var calendar: QuestionDataModel? { Self.calendar(store.state, context: context, store: store) }
    /// Offers to plan with Health until it is answered or the card is closed.
    public var health: AccessCardDataModel? { Self.health(store.state, context: context, store: store) }
    /// Yesterday's tasks to tick; while they wait, there is no timeline.
    public var yesterday: YesterdayCardDataModel? { Self.yesterday(store.state, context: context, store: store) }
    /// Today's date, on the left of its day.
    public var today: AgendaDateDataModel { Self.agendaDate(context.now, context: context) }
    public var timeline: [TimelineEntry] { Self.timeline(store.state, context: context, store: store) }
    private static let todayID = "today"
    /// The 6 days after today, each with its tasks; empty while yesterday's list waits.
    public var nextDays: [NextDay] { Self.nextDays(store.state, context: context, store: store) }
    /// Starts dragging the task of the entry with this identifier: every place it can be dropped shows a drop spot, and
    /// every other task to come can be swapped with it.
    public var startDrag: any Executable<String> {
        Action(id: "start_drag") { [store, context] entryID in
            let entries = Self.timeline(store.state, context: context, store: store)
                + Self.nextDays(store.state, context: context, store: store).flatMap(\.entries)
            guard let step = entries.first(where: { $0.id == entryID })?.step else { return }
            store.startDragging(step)
        }
    }
    /// Ends a drag that was not dropped.
    public var endDrag: any Executable<Void> {
        Action(id: "end_drag") { [store] _ in store.endDragging() }
    }
    public var areasTitle: String { localized("How things are", context.locale) }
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

    static func whyToday(_ state: TodayState, context: PresentationContext, flags: FeatureFlags) -> [String] {
        guard flags.showsCharge, let planned = state.planned else { return [] }
        let wording = wording(state, context: context)
        let timeStyle = context.timeStyle
        return planned.plan.items.compactMap { item in
            guard let task = wording.task(of: item), let step = task.steps.first(where: { $0.id == item.stepID }) else { return nil }
            let placement =
                switch item.reason {
                case .beforeBlock:
                    wording.busyBlocks.first { $0.interval.start >= item.interval.start }
                        .map { "before your \($0.interval.start.formatted(timeStyle)) meetings" } ?? "the first moment that fits"
                case .afterBlock: "right after your meetings"
                case .needsEvening: "kept for the evening"
                case .earliestFit: "the first moment that fits"
                }
            return "\(item.interval.start.formatted(timeStyle)) \(wording.title(of: step, in: task)): \(placement)"
        }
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

    static func calendar(_ state: TodayState, context: PresentationContext, store: TodayStore) -> QuestionDataModel? {
        guard let access = state.calendarAccess, access != .granted else { return nil }
        if let dismissed = state.calendarQuestionDismissed, context.calendar.isDate(dismissed, inSameDayAs: context.now) {
            return nil
        }
        let locale = context.locale
        return QuestionDataModel(
            text: localized("Tony doesn’t see your calendar yet, so he can’t plan around your meetings.", locale),
            answer: ButtonDataModel(
                title: localized("Connect calendar", locale),
                accessibilityIdentifier: "planAroundEvents",
                action: Action(id: "plan_around_events") { _ in Task { await store.planAroundEvents() } }
            ),
            dismiss: ButtonDataModel(
                title: localized("Dismiss", locale),
                accessibilityIdentifier: "dismissCalendarQuestion",
                action: Action(id: "dismiss_calendar_question", parameters: context.now) { now, _ in
                    store.perform { await $0.dismissCalendarQuestion(at: now) }
                }
            )
        )
    }

    static func health(_ state: TodayState, context: PresentationContext, store: TodayStore) -> AccessCardDataModel? {
        guard state.healthAccess == .notDetermined, !state.isHealthCardClosed else { return nil }
        let locale = context.locale
        return AccessCardDataModel(
            title: localized("Your energy", locale),
            text: localized("Tony can plan around how you slept and how your days go. He reads sleep, workouts, heart rate at night and steps.", locale),
            allow: ButtonDataModel(
                title: localized("Plan with your sleep", locale),
                accessibilityIdentifier: "planWithSleep",
                action: Action(id: "plan_with_sleep") { _ in Task { await store.planWithSleep() } }
            ),
            close: ButtonDataModel(
                title: localized("Close", locale),
                systemImage: "xmark",
                accessibilityIdentifier: "closeHealthCard",
                action: Action(id: "close_health_card", parameters: context.now) { now, _ in
                    store.perform { await $0.closeHealthCard(at: now) }
                }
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
            let past = AgendaItemDataModel.DoneItem(title: title, accessibilityLabel: localized("\(time), \(title), done", locale))
            entries.append((completion.date, 0, TimelineEntry(id: "done-\(completion.id.uuidString)", item: .done(past), startAfter: context.now)))
        }

        // Each meeting with its times; those over are dimmed and say so.
        let charge = { (date: Date) in store.flags.showsCharge ? planned.forecast?.charge(at: date).map { percent($0, locale: locale) } : nil }
        for event in wording.todaysEvents {
            let title = wording.eventTitle(event)
            let id = "event-\(event.interval.start.timeIntervalSinceReferenceDate)-\(title)"
            let isOver = event.interval.end <= context.now
            let start = event.interval.start.formatted(context.timeStyle)
            let item = AgendaItemDataModel.EventItem(
                title: title,
                time: ([times(of: event, context: context)] + [charge(event.interval.start)].compactMap(\.self)).joined(separator: " · "),
                colour: event.calendarColour.map(CalendarColour.init),
                isOver: isOver,
                accessibilityLabel: isOver ? localized("\(start), \(title), over", locale) : nil
            )
            let entry = TimelineEntry(id: id, item: .event(item), startAfter: isOver ? context.now : event.interval.end)
            entries.append((event.interval.start, isOver ? 0 : 3, entry))
        }

        // The rest question where the nap would go, just before its step.
        for rest in planned.plan.rests {
            guard
                let item = items.first(where: { $0.stepID == rest.beforeStepID }),
                let task = wording.task(of: item),
                let step = task.steps.first(where: { $0.id == item.stepID })
            else { continue }
            let question = QuestionDataModel(
                text: localized("A \(Int(rest.interval.duration / 60)) min nap before \(wording.title(of: step, in: task))? Tony thinks it will feel easier after.", locale),
                answer: ButtonDataModel(
                    title: localized("Add", locale),
                    accessibilityIdentifier: "addRest",
                    action: Action(id: "accept_rest", parameters: rest) { rest, _ in store.perform { await $0.acceptRest(rest) } }
                ),
                dismiss: ButtonDataModel(
                    title: localized("Dismiss", locale),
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
                time += " · " + percent(charge, locale: locale)
            }
            // A later step of a task waits while an earlier one is still planned today.
            let stepIndex = task.steps.firstIndex { $0.id == step.id } ?? 0
            let isWaiting = items.contains { other in
                other.taskID == task.id && (task.steps.firstIndex { $0.id == other.stepID } ?? stepIndex) < stepIndex
            }
            let mood: AgendaItemDataModel.TaskItem.State =
                if item.id == nowItemID { .now } else if isWaiting { .waiting } else if wording.isNeglected(task) { .neglected } else { .planned }
            let taskItem = AgendaItemDataModel.TaskItem(
                title: title,
                time: hasPassed ? nil : time,
                reason: wording.caption(for: task),
                colour: colour(of: task, among: planned.tasks),
                state: mood,
                check: ButtonDataModel(
                    title: localized("Mark \(title) as done", locale),
                    accessibilityIdentifier: "today-check-\(title)",
                    action: Action(id: "check", parameters: item) { item, _ in Task { await store.check(item) } }
                ),
                actions: actions,
                accessibilityIdentifier: "today-item-\(title)",
                moveEarlier: ButtonDataModel(
                    title: localized("Move earlier", locale),
                    action: Action(id: "move_earlier", parameters: item) { item, _ in store.perform { await $0.moveEarlier(item) } }
                ),
                moveLater: ButtonDataModel(
                    title: localized("Move later", locale),
                    action: Action(id: "move_later", parameters: item) { item, _ in store.perform { await $0.moveLater(item) } }
                ),
                swap: hasPassed ? nil : swapTarget(item, title: title, state: state, store: store)
            )
            let entry = TimelineEntry(id: item.stepID.uuidString, item: .task(taskItem), step: item, startAfter: item.interval.end)
            entries.append(hasPassed ? (waiting, 1, entry) : (item.interval.start, 3, entry))
        }
        // Debug builds: the forecast charge every 4 waking hours, where nothing starts in the 4 hours after.
        if store.flags.showsCharge, let forecast = planned.forecast {
            let day = context.calendar.startOfDay(for: context.now)
            let starts = items.map(\.interval.start) + wording.todaysEvents.map(\.interval.start)
            for hour in stride(from: 0, to: 24, by: 4) {
                guard
                    let date = context.calendar.date(byAdding: .hour, value: hour, to: day),
                    let charge = forecast.charge(at: date),
                    !starts.contains(where: { DateInterval(start: date, duration: 4 * 3600).contains($0) })
                else { continue }
                let minute = Int(date.timeIntervalSince(forecast.start) / 60)
                guard !(forecast.asleep.indices.contains(minute) && forecast.asleep[minute]) else { continue }
                let item = AgendaItemDataModel.charge(time: date.formatted(context.timeStyle), value: percent(charge, locale: locale))
                entries.append((date, 3, TimelineEntry(id: "charge-\(hour)", item: item, startAfter: date)))
            }
        }
        if nowItemID == nil {
            entries.append((context.now, 2, TimelineEntry(id: "now", item: .now(text: localized("Now", locale)), startAfter: context.now)))
        }

        // Ties keep the order added in: the waiting tasks stay in their planned order.
        let timeline = entries.enumerated()
            .sorted { ($0.element.start, $0.element.order, $0.offset) < ($1.element.start, $1.element.order, $1.offset) }
            .map(\.element.entry)
        // Nothing goes above the now line, or the task it goes through.
        let now = timeline.firstIndex { $0.id == "now" || $0.id == nowItemID?.uuidString }.map { $0 + 1 } ?? 0
        return withDropSpots(timeline, dayID: todayID, top: context.now, from: now, plan: planned.plan, dayContext: planned.context, state: state, context: context, store: store)
    }

    /// While a task is dragged, the day's entries with a drop spot in each gap from `first` on where the task can start:
    /// not before now, not on a meeting, and not right next to the task, where nothing would change. A gap starts right
    /// after the entry above it, or at `top` for the first.
    private static func withDropSpots(
        _ entries: [TimelineEntry],
        dayID: String,
        top: Date,
        from first: Int,
        plan: DayPlan,
        dayContext: DayContext,
        state: TodayState,
        context: PresentationContext,
        store: TodayStore
    ) -> [TimelineEntry] {
        guard let dragged = state.dragged, let tasks = state.planned?.tasks else { return entries }
        let isDragged = { (entry: TimelineEntry) in entry.step?.stepID == dragged.stepID && entry.step?.interval.start == dragged.interval.start }
        var result: [TimelineEntry] = []
        for gap in 0...entries.count {
            let above = gap > 0 ? entries[gap - 1] : nil
            let below = gap < entries.count ? entries[gap] : nil
            if gap >= first, !(above.map(isDragged) ?? false), !(below.map(isDragged) ?? false),
                let start = above.map(\.startAfter) ?? top,
                Planner.canMove(dragged, to: start, in: plan, tasks: tasks, context: dayContext, now: context.now)
            {
                let placement = Placement(item: dragged, start: start)
                let spot = DropSpotDataModel(
                    accessibilityIdentifier: "dropSpot",
                    drop: Action(id: "drop_on_spot", parameters: placement) { placement, _ in
                        store.endDragging()
                        store.perform { await $0.move(placement.item, to: placement.start) }
                    }
                )
                result.append(TimelineEntry(id: "spot-\(dayID)-\(gap)", item: .dropSpot(spot), startAfter: start))
            }
            if let below {
                result.append(below)
            }
        }
        return result
    }

    /// Where a dragged step goes.
    private struct Placement: Equatable {
        var item: DayPlan.Item
        var start: Date
    }

    /// While another task is dragged, dropping it on this one swaps the two.
    private static func swapTarget(_ item: DayPlan.Item, title: String, state: TodayState, store: TodayStore) -> DropSpotDataModel? {
        guard let dragged = state.dragged, dragged.taskID != item.taskID else { return nil }
        return DropSpotDataModel(
            accessibilityIdentifier: "swap-\(title)",
            drop: Action(id: "swap", parameters: [dragged, item]) { items, _ in
                store.endDragging()
                store.perform { await $0.swap(items[0], with: items[1]) }
            }
        )
    }

    /// Each later day of the week: its meetings and its tasks, each task once at its time, in time order. Its tasks move
    /// like today's, and go to their next good day with Not that day, unless they have a deadline.
    static func nextDays(_ state: TodayState, context: PresentationContext, store: TodayStore) -> [NextDay] {
        guard let planned = state.planned, planned.unchecked.isEmpty else { return [] }
        let locale = context.locale
        let wording = wording(state, context: context)
        return zip(planned.week.days, planned.contexts).dropFirst().map { day, dayContext in
            let id = "day-\(day.date.timeIntervalSinceReferenceDate)"
            var entries: [(start: Date, entry: TimelineEntry)] = []
            for event in planned.events where context.calendar.isDate(event.interval.start, inSameDayAs: day.date) {
                let title = wording.eventTitle(event)
                let item = AgendaItemDataModel.event(
                    .init(title: title, time: times(of: event, context: context), colour: event.calendarColour.map(CalendarColour.init))
                )
                let entry = TimelineEntry(id: "\(id)-event-\(event.interval.start.timeIntervalSinceReferenceDate)-\(title)", item: item, startAfter: event.interval.end)
                entries.append((event.interval.start, entry))
            }
            var seen: Set<UUID> = []
            for item in day.plan.items where seen.insert(item.taskID).inserted {
                guard let task = planned.tasks.first(where: { $0.id == item.taskID }) else { continue }
                let end = day.plan.items.filter { $0.taskID == task.id }.map(\.interval.end).max() ?? item.interval.end
                let row = AgendaItemDataModel.TaskItem(
                    title: task.name,
                    time: item.interval.start.formatted(context.timeStyle),
                    colour: colour(of: task, among: planned.tasks),
                    actions: task.mustHappenBy == nil
                        ? [
                            ButtonDataModel(
                                title: localized("Not that day", locale),
                                accessibilityIdentifier: "later-notThatDay",
                                action: Action(id: "not_that_day", parameters: item) { item, _ in store.perform { await $0.notThatDay(item) } }
                            )
                        ]
                        : [],
                    accessibilityIdentifier: "later-item-\(task.name)",
                    moveEarlier: ButtonDataModel(
                        title: localized("Move earlier", locale),
                        action: Action(id: "move_earlier", parameters: item) { item, _ in store.perform { await $0.moveEarlier(item) } }
                    ),
                    moveLater: ButtonDataModel(
                        title: localized("Move later", locale),
                        action: Action(id: "move_later", parameters: item) { item, _ in store.perform { await $0.moveLater(item) } }
                    ),
                    swap: swapTarget(item, title: task.name, state: state, store: store)
                )
                entries.append((item.interval.start, TimelineEntry(id: "\(id)-\(item.stepID.uuidString)", item: .task(row), step: item, startAfter: end)))
            }
            var sorted = entries.enumerated().sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }.map(\.element.entry)
            if sorted.isEmpty {
                let nothing = AgendaItemDataModel.nothingPlanned(title: localized("Nothing planned", locale), detail: localized("Rest day", locale))
                sorted = [TimelineEntry(id: "\(id)-nothing", item: nothing)]
            }
            // A drop at the top of a later day starts when the day's first free time does.
            let top = dayContext.blocks.first { $0.window != .night }?.interval.start ?? dayContext.interval.start
            return NextDay(
                id: id,
                date: agendaDate(day.date, context: context),
                top: top,
                entries: withDropSpots(sorted, dayID: id, top: top, from: 0, plan: day.plan, dayContext: dayContext, state: state, context: context, store: store)
            )
        }
    }

    static func agendaDate(_ date: Date, context: PresentationContext) -> AgendaDateDataModel {
        let locale = context.locale
        let style = Date.FormatStyle(timeZone: context.calendar.timeZone).locale(locale)
        return AgendaDateDataModel(
            weekday: date.formatted(style.weekday(.abbreviated)).uppercased(with: locale),
            day: date.formatted(style.day()),
            accessibilityLabel: date.formatted(context.dayStyle)
        )
    }

    /// A task keeps an area colour by its place in the list.
    private static func colour(of task: TonyTask, among tasks: [TonyTask]) -> AreaColour {
        let colours = AreaColour.allCases
        let index = tasks.sorted { $0.rank < $1.rank }.firstIndex { $0.id == task.id } ?? 0
        return colours[index % colours.count]
    }

    /// When an event starts and ends: 10:00 – 10:15.
    private static func times(of event: CalendarEvent, context: PresentationContext) -> String {
        "\(event.interval.start.formatted(context.timeStyle)) – \(event.interval.end.formatted(context.timeStyle))"
    }

    /// Debug builds: a forecast charge, in %.
    private static func percent(_ charge: Double, locale: Locale) -> String {
        (charge / 100).formatted(.percent.precision(.fractionLength(0)).locale(locale))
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

extension CalendarColour {
    init(_ colour: CalendarEvent.Colour) {
        self.init(red: colour.red, green: colour.green, blue: colour.blue)
    }
}
