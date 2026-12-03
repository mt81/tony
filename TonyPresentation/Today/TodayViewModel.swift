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
    /// Skip today and Keep today lighter.
    public var dayMenu: MenuDataModel { Self.dayMenu(store.state, context: context, store: store) }
    /// Says which day mode is on, with Undo; nil when none is.
    public var modeLine: NoticeLineDataModel? { Self.modeLine(store.state, context: context, store: store) }
    /// Asks to connect the calendar while Tony cannot read it; nil once he can, and for the rest of a day it was dismissed.
    public var calendar: QuestionDataModel? { Self.calendar(store.state, context: context, store: store) }
    /// Offers to plan with Health until it is answered or the card is closed.
    public var health: AccessCardDataModel? { Self.health(store.state, context: context, store: store) }
    /// Asks to turn on notifications while they are off; nil once they are on, and for the rest of a day it was dismissed.
    public var notifications: QuestionDataModel? { Self.notifications(store.state, context: context, store: store) }
    /// Yesterday's tasks to tick; while they wait, there is no timeline.
    public var yesterday: YesterdayCardDataModel? { Self.yesterday(store.state, context: context, store: store) }
    /// Today's date, on the left of its day.
    public var today: AgendaDateDataModel { context.agendaDate(context.now) }
    public var timeline: [TimelineEntry] { TodayTimeline.entries(store.state, context: context, store: store) }
    /// A task dragged in the timeline starts right after the entry above its new place, or now at the top.
    public var move: any Executable<Move> {
        Action(id: "move_in_timeline") { [store, context] move in
            let timeline = TodayTimeline.entries(store.state, context: context, store: store)
            guard
                let source = move.source.first,
                timeline.indices.contains(source),
                let step = timeline[source].step,
                let start = DayPlan.startOfMovedEntry(ends: timeline.map(\.startAfter), from: source, to: move.destination, now: context.now)
            else { return }
            store.perform { await $0.move(step, to: start) }
        }
    }
    /// The 6 days after today, each with its tasks; empty while yesterday's list waits.
    public var nextDays: [NextDay] { TodayNextDays.days(store.state, context: context, store: store) }
    public var areasTitle: String { localized("How things are", context.locale) }
    /// The task form, while a task is being added.
    public var editor: TaskEditorDataModel? { Self.editor(store.state, context: context, store: store) }
    public var alert: AlertDataModel? { Self.alert(store.state, context: context, store: store) }
    /// The + : a new task, or an existing one added to today.
    public var add: FloatingMenuDataModel { Self.add(store.state, context: context, store: store) }
    /// The sheet that adds an existing task to today, while it is open.
    public var addExisting: AddToTodayDataModel? { TodayAddExisting.sheet(store.state, context: context, store: store) }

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

    private static func wording(_ state: TodayState, context: PresentationContext) -> TodayWording {
        TodayWording(planned: state.planned, userName: state.userName, context: context)
    }
}
