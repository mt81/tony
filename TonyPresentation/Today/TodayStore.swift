import Foundation
import TonyCore

/// Holds the Today tab's state and is the only thing that changes it.
@MainActor
public final class TodayStore {
    let state = TodayState()

    private let coordinator: PlanCoordinator
    private let permissions: PermissionStore
    private let briefingWriter: BriefingWriter
    private let repository: any Repository
    private let catalog: (any TaskCatalog)?
    /// Reads the sentence a new task is typed in, with the rules; nil when there is no model.
    private let languageService: (any LanguageService)?
    private let calendar: Calendar
    /// The language of the briefing and of the catalogue's answers.
    private let locale: Locale
    let flags: FeatureFlags
    /// How long typing must pause before the catalogue is asked.
    private let suggestionDelay: Duration

    /// The task form's latest lookup. A new one cancels it.
    private(set) var editorWork: Task<Void, Never>?
    /// The latest task added from the sheet, until it is planned.
    private(set) var addingWork: Task<Void, Never>?
    /// The latest change to the plan started from a menu, a question or a drag, until it is shown.
    private(set) var planWork: Task<Void, Never>?
    /// The plan the model is wording, so that it is asked once per plan.
    private var wordingPlan: DayPlan?

    public init(
        coordinator: PlanCoordinator,
        permissions: PermissionStore,
        briefingWriter: BriefingWriter,
        repository: any Repository,
        catalog: (any TaskCatalog)?,
        languageService: (any LanguageService)? = nil,
        calendar: Calendar,
        locale: Locale,
        flags: FeatureFlags = .local,
        suggestionDelay: Duration = .milliseconds(400)
    ) {
        self.coordinator = coordinator
        self.permissions = permissions
        self.briefingWriter = briefingWriter
        self.repository = repository
        self.catalog = catalog
        self.languageService = languageService
        self.calendar = calendar
        self.locale = locale
        self.flags = flags
        self.suggestionDelay = suggestionDelay
    }

    /// Plans the day, and reads the name and calendar access. Called when Today appears and when the app comes back.
    public func load() async {
        await coordinator.start()
        let preferences = (try? await repository.preferences()) ?? []
        let name = preferences.first { $0.key == Preference.userNameKey }?.value ?? ""
        state.userName = name.isEmpty ? nil : name
        state.calendarQuestionDismissed = preferences.first { $0.key == Preference.calendarQuestionDismissedKey }?.date
        state.calendarAccess = await permissions.status(of: .calendar)
        state.isHealthCardClosed = preferences.contains { $0.key == Preference.healthCardClosedKey }
        state.healthAccess = await permissions.status(of: .health)
        state.notificationsQuestionDismissed = preferences.first { $0.key == Preference.notificationsQuestionDismissedKey }?.date
        state.notificationsAccess = await permissions.status(of: .notifications)
        await show(await coordinator.current)
    }

    /// Shows each new plan for as long as the caller waits.
    public func followPlans() async {
        for await planned in await coordinator.plans() {
            await show(planned)
        }
    }

    func check(_ item: DayPlan.Item) async {
        await record(.done, on: item)
    }

    func uncheck(_ completion: Completion) async {
        do {
            try await coordinator.uncheck(completion)
        } catch {
            state.failure = .answer
            return
        }
        await show(await coordinator.current)
    }

    func postpone(_ item: DayPlan.Item) async {
        await record(.later, on: item)
    }

    func refuse(_ item: DayPlan.Item) async {
        await record(.notToday, on: item)
    }

    func planAroundEvents() async {
        let access = await permissions.request(.calendar)
        state.calendarAccess = access
        if access == .granted {
            await coordinator.calendarChanged()
            await show(await coordinator.current)
        }
    }

    /// Asks for Health through the permission sheet; once answered, plans again with it.
    func planWithSleep() async {
        let access = await permissions.request(.health)
        state.healthAccess = access
        if access != .notDetermined {
            await coordinator.refresh()
            await show(await coordinator.current)
        }
    }

    /// Hides the health card for good, across launches.
    func closeHealthCard(at date: Date) async {
        state.isHealthCardClosed = true
        try? await repository.save(Preference(key: Preference.healthCardClosedKey, value: "", sourceSentence: "", date: date))
    }

    /// Hides the calendar question until the day after `date`, across launches.
    func dismissCalendarQuestion(at date: Date) async {
        state.calendarQuestionDismissed = date
        try? await repository.save(Preference(key: Preference.calendarQuestionDismissedKey, value: "", sourceSentence: "", date: date))
    }

    func turnOnNotifications() async {
        let access = await permissions.request(.notifications)
        state.notificationsAccess = access
        if access == .granted {
            await coordinator.refresh()
        }
    }

    /// Hides the notifications question until the day after `date`, across launches.
    func dismissNotificationsQuestion(at date: Date) async {
        state.notificationsQuestionDismissed = date
        try? await repository.save(Preference(key: Preference.notificationsQuestionDismissedKey, value: "", sourceSentence: "", date: date))
    }

    func tickYesterday(_ taskID: UUID, isDone: Bool) {
        if isDone {
            state.ticked.insert(taskID)
        } else {
            state.ticked.remove(taskID)
        }
    }

    /// Answers yesterday's list with the ticked tasks, and has today planned.
    func planToday() async {
        do {
            try await coordinator.answerYesterday(done: state.ticked)
        } catch {
            state.failure = .answer
            return
        }
        state.ticked = []
        await show(await coordinator.current)
    }

    /// Opens the task form on the composer.
    public func startAdding(id: UUID, stepID: UUID, now: Date) {
        state.editor = .newTask(id: id, stepID: stepID, now: now)
    }

    func openAddExisting() {
        state.addingSearch = ""
    }

    func searchExisting(_ text: String) {
        state.addingSearch = text
    }

    func closeAddExisting() {
        state.addingSearch = nil
    }

    /// Closes the sheet and puts the task in today's plan.
    func pickExisting(_ taskID: UUID) {
        state.addingSearch = nil
        addingWork = Task { [weak self] in
            await self?.addToToday(taskID)
        }
    }

    /// Waits until the task picked last is in today's plan, or counted done, and the change started last is made.
    func settle() async {
        await addingWork?.value
        await planWork?.value
    }

    /// Starts a change to the plan from a control, which does not wait for it.
    func perform(_ work: @escaping @MainActor (TodayStore) async -> Void) {
        planWork = Task { [weak self] in
            guard let self else { return }
            await work(self)
        }
    }

    /// Turns a day mode on in place of the one on; nil undoes it.
    func setMode(_ mode: DayMode?) async {
        await coordinator.setMode(mode)
        await show(await coordinator.current)
    }

    /// The rest question's Add: a nap, named in the user's language, joins today at the rest's time.
    func acceptRest(_ rest: DayPlan.Rest) async {
        do {
            try await coordinator.acceptRest(rest, named: localized("Nap", locale))
        } catch {
            state.failure = .task
            return
        }
        await show(await coordinator.current)
    }

    /// The rest question's ✕.
    func dismissRest(_ rest: DayPlan.Rest) async {
        await coordinator.dismissRest(rest)
        await show(await coordinator.current)
    }

    func move(_ item: DayPlan.Item, to start: Date) async {
        await coordinator.move(item, to: start)
        await show(await coordinator.current)
    }

    /// Not that day: the task goes to its next good day.
    func notThatDay(_ item: DayPlan.Item) async {
        await coordinator.notThatDay(item)
        await show(await coordinator.current)
    }

    func moveEarlier(_ item: DayPlan.Item) async {
        await coordinator.moveEarlier(item)
        await show(await coordinator.current)
    }

    func moveLater(_ item: DayPlan.Item) async {
        await coordinator.moveLater(item)
        await show(await coordinator.current)
    }

    private func addToToday(_ taskID: UUID) async {
        await coordinator.addToToday(taskID)
        state.addedTaskID = taskID
        await show(await coordinator.current)
    }

    /// The task just added is already done: it counts as done now and leaves the plan.
    func answerAlreadyDone() {
        guard let taskID = state.addedTaskID else { return }
        state.addedTaskID = nil
        addingWork = Task { [weak self] in
            await self?.markDone(taskID)
        }
    }

    /// The task just added stays planned.
    func closeAlreadyDone() {
        state.addedTaskID = nil
    }

    private func markDone(_ taskID: UUID) async {
        do {
            try await coordinator.markDone(taskID)
        } catch {
            state.failure = .answer
            return
        }
        await show(await coordinator.current)
    }

    func edit(_ action: TaskEditor.Action) {
        guard var editor = state.editor else { return }
        let effects = TaskEditor.reduce(&editor, action)
        state.editor = editor
        for effect in effects {
            editorWork?.cancel()
            editorWork = Task { [weak self] in
                await self?.run(effect)
            }
        }
    }

    func cancelEditing() {
        editorWork?.cancel()
        state.editor = nil
    }

    func saveEditor() async {
        guard let editor = state.editor, editor.isValid else { return }
        editorWork?.cancel()
        state.editor = nil
        do {
            try await repository.save(editor.editedTask)
        } catch {
            state.failure = .task
            return
        }
        await coordinator.tasksChanged()
        await show(await coordinator.current)
    }

    func dismissAlert() {
        state.failure = nil
    }

    private func record(_ action: PlanAction, on item: DayPlan.Item) async {
        do {
            try await coordinator.record(action, on: item)
        } catch {
            state.failure = .answer
            return
        }
        await show(await coordinator.current)
    }

    /// Shows the plan, and has the model word it when it is new. Keeps the plan on screen when there is none.
    func show(_ planned: PlannedDay?) async {
        guard let planned else { return }
        state.planned = planned
        // While yesterday's list waits for an answer, there is no plan to word.
        guard planned.unchecked.isEmpty, state.briefing?.plan != planned.plan, wordingPlan != planned.plan else { return }
        wordingPlan = planned.plan
        let context = PresentationContext(now: planned.plannedAt, calendar: calendar, locale: locale)
        let request = TodayWording(planned: planned, userName: nil, context: context).briefingRequest
        let text = await briefingWriter.briefing(for: request)
        if wordingPlan == planned.plan {
            wordingPlan = nil
        }
        if let text {
            state.briefing = TodayState.WordedBriefing(plan: planned.plan, text: text)
        }
    }

    private func run(_ effect: TaskEditor.Effect) async {
        let action: TaskEditor.Action? =
            switch effect {
            case .suggestSteps(let name):
                await TaskEditor.suggestSteps(forName: name, catalog: catalog, locale: locale, after: suggestionDelay)
            case .read(let sentence, let now):
                await TaskEditor.read(sentence: sentence, now: now, calendar: calendar, locale: locale, service: languageService)
            }
        guard !Task.isCancelled, let action else { return }
        edit(action)
    }
}
