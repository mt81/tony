#if DEBUG
import Foundation
import TonyCore

/// Keeps what previews save, in memory. Previews only: tests have their own fakes.
actor PreviewRepository: Repository {
    private var storedTasks: [TonyTask]
    private var storedSchedulerTasks: [SchedulerTask] = []
    private var storedLog: [SchedulerTask]
    private var storedModes: [Date: DayMode] = [:]
    private var storedRoutine: Routine?
    private var storedPreferences: [Preference]

    init(tasks: [TonyTask] = [], log: [SchedulerTask] = [], routine: Routine? = nil, preferences: [Preference] = []) {
        storedTasks = tasks
        storedLog = log
        storedRoutine = routine
        storedPreferences = preferences
    }

    func tasks() -> [TonyTask] { storedTasks }
    func save(_ task: TonyTask) {
        storedTasks.removeAll { $0.id == task.id }
        storedTasks.append(task)
    }
    func deleteTask(id: UUID) { storedTasks.removeAll { $0.id == id } }
    func reorderTasks(_ orderedIDs: [UUID]) {}
    func schedulerTasks() -> [SchedulerTask] { storedSchedulerTasks }
    func save(_ schedulerTasks: [SchedulerTask]) { storedSchedulerTasks = schedulerTasks }
    func taskLog() -> [SchedulerTask] { storedLog }
    func complete(_ task: SchedulerTask) { storedLog.append(task) }
    func undo(_ task: SchedulerTask) { storedLog.removeAll { $0.id == task.id } }
    func routine() -> Routine? { storedRoutine }
    func save(_ routine: Routine) { storedRoutine = routine }
    func preferences() -> [Preference] { storedPreferences }
    func save(_ preference: Preference) {
        storedPreferences.removeAll { $0.key == preference.key }
        storedPreferences.append(preference)
    }
    func dayModes() -> [Date: DayMode] { storedModes }
    func save(_ mode: DayMode?, on day: Date) { storedModes[day] = mode }
    func nights() -> [Night] { [] }
    func save(_ night: Night) {}
    func deleteNight(on day: Date) {}
    func workoutDays() -> [WorkoutDay] { [] }
    func save(_ workoutDay: WorkoutDay) {}
}

/// A calendar with fixed events, none by default. Previews only.
struct PreviewCalendarSource: CalendarSource {
    var events: [CalendarEvent] = []

    func events(in interval: DateInterval) -> [CalendarEvent] { events }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

/// No Health data, as when reading is refused. Previews only.
struct PreviewHealthSource: HealthSource {
    func reading(in interval: DateInterval) -> HealthReading { .unavailable }
}

/// No forecast, as when the weather cannot be read. Previews only.
struct PreviewWeatherSource: WeatherSource {
    func condition(on day: Date, at place: Place) -> WeatherCondition? { nil }
}

/// A permission that stays as it is, whatever is asked. Previews only.
struct PreviewPermissionProvider: PermissionProvider {
    var permission = Permission.calendar
    var fixedStatus: PermissionStatus

    func status() -> PermissionStatus { fixedStatus }
    func request() -> PermissionStatus { fixedStatus }
}
#endif
