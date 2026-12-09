import Foundation
import TonyCore

/// Holds the Today tab's state and is the only thing that changes it.
@MainActor
public final class TodayStore {
    let state = TodayState()

    let coordinator: SchedulerCoordinator
    private let permissions: PermissionStore
    private let briefingWriter: BriefingWriter
    let repository: any Repository
    let catalog: (any TaskCatalog)?
    /// Reads the sentence a new task is typed in, with the rules; nil when there is no model.
    let languageService: (any LanguageService)?
    let calendar: Calendar
    /// The language of the briefing and of the catalogue's answers.
    let locale: Locale
    let flags: FeatureFlags
    /// How long typing must pause before the catalogue is asked.
    let suggestionDelay: Duration

    /// The task form's latest lookup. A new one cancels it.
    var editorWork: Task<Void, Never>?
    /// The latest task added from the sheet, until it is planned.
    private(set) var addingWork: Task<Void, Never>?
    /// The latest change to the plan started from a menu, a question or a drag, until it is shown.
    private(set) var planWork: Task<Void, Never>?
    /// The header request the model is asked, so that it is asked once per request.
    private var headerRequest: HeaderRequest?

    public init(
        coordinator: SchedulerCoordinator,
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

    /// Opens the task form on the composer.
    func startAdding(id: UUID, stepID: UUID, now: Date) {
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

    func dismissAlert() {
        state.failure = nil
    }

    /// Shows the plan, and has the model word the header when its request is new. Keeps the plan on screen when there is none.
    func show(_ planned: PlannedDay?) async {
        guard let planned else { return }
        state.planned = planned
        let context = PresentationContext(now: planned.plannedAt, calendar: calendar, locale: locale)
        let request = TodayWording(planned: planned, userName: nil, context: context).headerRequest
        guard request != headerRequest else { return }
        headerRequest = request
        state.headerLine = nil
        let line = await briefingWriter.wording(for: request)
        guard headerRequest == request else { return }
        state.headerLine = line
        // A model that could not answer is asked again with the next plan.
        if line == nil {
            headerRequest = nil
        }
    }
}
