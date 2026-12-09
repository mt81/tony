import HealthKit
import SwiftUI
import UIKit
import UserNotifications
import WidgetKit
import TonyAdapters
import TonyCore
import TonyLog
import TonyUIKit
import TonyPresentation
import TonyStore

@main
struct TonyApp: App {
    @State private var stores = AppStores()

    var body: some Scene {
        WindowGroup {
            RootView(stores: stores)
                .tint(TonyColor.accentText)
                .preferredColorScheme(.light)
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) {
            await refreshInBackground()
        }
    }

    private func refreshInBackground() async {
        guard let stores else {
            // Nothing to refresh, but the chain goes on.
            await BackgroundRefresh.submit(after: Date())
            return
        }
        await stores.refresh(.appRefresh)
    }
}

/// Every store of the app, on one repository and one plan coordinator. Nil when the tasks cannot be opened.
@MainActor
struct AppStores {
    let now: @Sendable () -> Date
    let coordinator: SchedulerCoordinator
    let permissions: PermissionStore
    let today: TodayStore
    let notifications: NotificationFeed
    let logging: AppLog
    private let healthSource: HealthKitSource
    private let notificationPresenter: NotificationPresenter
    let tasks: Store<TasksFeature>
    let you: YouStore
    let calendarDebug: Store<CalendarDebugFeature>
    let modelCheck: Store<ModelCheckFeature>

    init?() {
        logging = AppLogging.start()
        let now = Self.clock()
        guard let repository = try? Self.repository(now: now()) else { return nil }
        // Stands in for the catalogue service (D14) until it exists.
        let catalog = Bundle.main.url(forResource: "TaskCatalog", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? TableTaskCatalog(json: $0) }
        let calendarSource = EventKitCalendarSource()
        let languageService = FoundationModelsLanguageService()
        let healthStore = HKHealthStore()
        let healthSource = HealthKitSource(store: healthStore)
        self.healthSource = healthSource

        self.now = now
        coordinator = SchedulerCoordinator(
            repository: repository,
            calendarSource: calendarSource,
            weatherSource: MetNorwayWeatherSource(calendar: .current),
            healthSource: healthSource,
            calendar: .current,
            now: now
        )
        let permissions = PermissionStore(providers: [EventKitCalendarPermission(), HealthKitPermission(store: healthStore), UserNotificationsPermission()]) {
            guard let settings = URL(string: UIApplication.openSettingsURLString) else { return }
            UIApplication.shared.open(settings)
        }
        self.permissions = permissions
        let briefingWriter = BriefingWriter(service: languageService)
        today = TodayStore(
            coordinator: coordinator,
            permissions: permissions,
            briefingWriter: briefingWriter,
            repository: repository,
            catalog: catalog,
            languageService: languageService,
            calendar: .current,
            locale: .current
        )
        let buttons = NotificationAction.allCases.map {
            NotificationButton(identifier: $0.rawValue, title: $0.title(locale: .current), isDestructive: $0 == .notToday)
        }
        let scheduler = UserNotificationsScheduler(buttons: buttons)
        notifications = NotificationFeed(coordinator: coordinator, scheduler: scheduler, briefingWriter: briefingWriter, calendar: .current, locale: .current) { Date() }
        // Set while the app launches, so a notification action that launches it in the background is delivered.
        let responder = NotificationResponder(coordinator: coordinator, feed: notifications) { WidgetCenter.shared.reloadAllTimelines() }
        notificationPresenter = NotificationPresenter { identifier, stepID in
            guard let action = NotificationAction(rawValue: identifier) else { return }
            await responder.respond(to: action, stepID: stepID)
        }
        UNUserNotificationCenter.current().delegate = notificationPresenter
        scheduler.registerTaskButtons()
        tasks = Store(
            state: TasksFeature.State(),
            environment: TasksFeature.Environment(repository: repository, catalog: catalog, languageService: languageService, locale: .current, calendar: .current, coordinator: coordinator)
        )
        you = YouStore(
            repository: repository,
            permissions: permissions,
            coordinator: coordinator,
            languageService: languageService,
            calendar: .current,
            locale: .current,
            now: now
        )
        calendarDebug = Store(
            state: CalendarDebugFeature.State(),
            environment: CalendarDebugFeature.Environment(permissions: permissions, repository: repository, coordinator: coordinator)
        )
        modelCheck = Store(state: ModelCheckFeature.State(), environment: ModelCheckEnvironment.live)
        observeHealth()
        permissions.didGrant = { [self] permission in
            if permission == .health {
                observeHealth()
            }
        }
    }

    /// Observing needs Health access, so it is tried at each launch and again once access is granted.
    private func observeHealth() {
        Task { [self] in
            await healthSource.observeNewData { await refresh(.health) }
        }
    }

    /// Plans again, from the calendar, Health and weather, and schedules the notifications of the new plan.
    func refresh(_ trigger: RefreshTrigger) async {
        let clock = ContinuousClock.now
        // First, so the chain goes on whatever happens to this run; it replaces the pending request.
        await BackgroundRefresh.submit(after: now())
        await coordinator.refresh()
        await notifications.reschedule()
        // Retries what failed to register.
        observeHealth()
        let duration = (ContinuousClock.now - clock) / .seconds(1)
        Logger.shared.log(.info, [.refresh], "refresh \(trigger.rawValue) took \(duration.formatted(.number.precision(.fractionLength(1)))) s")
    }

    private static func clock() -> @Sendable () -> Date {
        #if DEBUG
        // Debug builds only: `-now 08:00` freezes the clock at that time today, to see the plan at another hour.
        let parts = (UserDefaults.standard.string(forKey: "now") ?? "").split(separator: ":").compactMap { Int($0) }
        if parts.count == 2, let frozen = Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: Date()) {
            return { frozen }
        }
        #endif
        return { Date() }
    }

    private static func repository(now: Date) throws -> SwiftDataRepository {
        #if DEBUG
        // Debug builds only, for UI tests: `-tasks '({name = "Gym"; everyDays = 3;}, {name = "Taxes"; dueToday = YES;})'`
        // starts on a store in memory holding those tasks, each made like a new task from the form.
        if let seeds = UserDefaults.standard.array(forKey: "tasks") as? [[String: String]] {
            return try .inMemory(
                holding: seeds.map { seed in
                    var editor = TaskEditor.State.newTask(id: UUID(), stepID: UUID(), now: now)
                    editor.task.name = seed["name"] ?? ""
                    if let days = seed["everyDays"].flatMap(Int.init) {
                        editor.task.schedule = .repeating(.every(days, .day))
                    }
                    if seed["dueToday"] == "YES" {
                        editor.task.schedule = .onceBetween(start: now, end: now)
                        editor.deadlineKind = .anytimeBefore
                    }
                    return editor.editedTask
                }
            )
        }
        #endif
        return try .appGroup()
    }
}
