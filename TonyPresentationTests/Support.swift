import Foundation
import Synchronization
import Testing
import TonyCore
@testable import TonyPresentation

enum Sample {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.firstWeekday = 2
        return calendar
    }()

    /// Day 2 is Monday 2 November 2026.
    static func november(_ day: Int, hour: Int = 12) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour)))
    }

    static func context(day: Int = 10, language: String = "en") throws -> PresentationContext {
        PresentationContext(now: try november(day), calendar: calendar, locale: Locale(identifier: language))
    }

    static func identifier(_ number: Int) throws -> UUID {
        try #require(UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", number)))
    }

    static func task(
        _ number: Int,
        _ name: String,
        cadence: Cadence? = .every(5, .day),
        requirements: Requirements = Requirements(),
        mustHappenBy: Date? = nil
    ) throws -> TonyTask {
        let schedule: Schedule = cadence.map { .repeating($0) } ?? .onceBetween(start: nil, end: mustHappenBy)
        return TonyTask(
            id: try identifier(number),
            name: name,
            icon: "⭐️",
            schedule: schedule,
            rank: number,
            requirements: requirements,
            steps: [Subtask(id: try identifier(number * 100), name: name, duration: 30 * 60)],
            createdAt: try november(1)
        )
    }

    /// The task's first step, done on the day.
    static func done(_ task: TonyTask, day: Int) throws -> SchedulerTask {
        let step = try #require(task.steps.first)
        let date = try november(day)
        return SchedulerTask(
            id: UUID(),
            taskID: task.id,
            subtaskID: step.id,
            setID: UUID(),
            name: step.name,
            icon: task.icon,
            duration: step.duration,
            minimumGapToNextStep: 0,
            requirements: task.requirements,
            effort: task.effort,
            timing: .flexible(notBefore: nil, by: nil),
            scheduledAt: date,
            completedAt: date
        )
    }
}

extension TaskHistory {
    static let empty = TaskHistory(log: [], scheduled: [])
}

/// Keeps what the feature sends, so a test can tap a data model and see the action.
@MainActor
final class SentActions<Action> {
    private(set) var actions: [Action] = []

    func send(_ action: Action) {
        actions.append(action)
    }
}

actor FakeRepository: Repository {
    private var storedTasks: [TonyTask]
    private var storedSchedulerTasks: [SchedulerTask] = []
    private var storedLog: [SchedulerTask] = []
    private var storedModes: [Date: DayMode] = [:]
    private(set) var savedTasks: [TonyTask] = []
    private(set) var reorders: [[UUID]] = []
    var failsOnSave = false

    init(tasks: [TonyTask] = []) {
        storedTasks = tasks
    }

    func setFailsOnSave(_ fails: Bool) {
        failsOnSave = fails
    }

    func tasks() -> [TonyTask] { storedTasks }

    func save(_ task: TonyTask) throws {
        if failsOnSave { throw CocoaError(.fileWriteUnknown) }
        savedTasks.append(task)
        if let index = storedTasks.firstIndex(where: { $0.id == task.id }) {
            storedTasks[index] = task
        } else {
            storedTasks.append(task)
        }
    }

    func deleteTask(id: UUID) {
        storedTasks.removeAll { $0.id == id }
    }

    func reorderTasks(_ orderedIDs: [UUID]) {
        reorders.append(orderedIDs)
    }

    func schedulerTasks() -> [SchedulerTask] { storedSchedulerTasks }
    func save(_ schedulerTasks: [SchedulerTask]) throws {
        if failsOnSave { throw CocoaError(.fileWriteUnknown) }
        storedSchedulerTasks = schedulerTasks
    }
    func taskLog() -> [SchedulerTask] { storedLog }
    func complete(_ task: SchedulerTask) throws {
        if failsOnSave { throw CocoaError(.fileWriteUnknown) }
        storedLog.append(task)
    }
    func undo(_ task: SchedulerTask) throws {
        if failsOnSave { throw CocoaError(.fileWriteUnknown) }
        storedLog.removeAll { $0.id == task.id }
    }
    private var storedRoutine: Routine?
    private var storedPreferences: [Preference] = []

    func routine() -> Routine? { storedRoutine }
    func save(_ routine: Routine) throws {
        if failsOnSave { throw CocoaError(.fileWriteUnknown) }
        storedRoutine = routine
    }
    func preferences() -> [Preference] { storedPreferences }
    func save(_ preference: Preference) {
        storedPreferences.removeAll { $0.key == preference.key }
        storedPreferences.append(preference)
    }

    func dayModes() -> [Date: DayMode] { storedModes }
    func save(_ mode: DayMode?, on day: Date) throws {
        if failsOnSave { throw CocoaError(.fileWriteUnknown) }
        storedModes[day] = mode
    }

    private var storedNights: [Night] = []
    private var storedWorkoutDays: [WorkoutDay] = []

    func nights() -> [Night] { storedNights }
    func save(_ night: Night) {
        storedNights.removeAll { $0.day == night.day }
        storedNights.append(night)
    }
    func deleteNight(on day: Date) { storedNights.removeAll { $0.day == day } }
    func workoutDays() -> [WorkoutDay] { storedWorkoutDays }
    func save(_ workoutDay: WorkoutDay) {
        storedWorkoutDays.removeAll { $0.day == workoutDay.day }
        storedWorkoutDays.append(workoutDay)
    }
}

struct FakeCatalog: TaskCatalog {
    func template(forTaskNamed name: String, locale: Locale) -> TaskTemplate? {
        guard name.localizedCaseInsensitiveContains("laundry") else { return nil }
        return TaskTemplate(
            steps: [
                StepTemplate(name: "Load", duration: 600, minimumGapToNextStep: 2700),
                StepTemplate(name: "Fold", duration: 900)
            ],
            effort: Effort(physical: .light, mental: .none, feeling: .tedious)
        )
    }
}

struct FakeCalendarSource: CalendarSource {
    var events: [CalendarEvent] = []

    /// Busy events without titles.
    init(busyIntervals: [DateInterval] = []) {
        events = busyIntervals.map { CalendarEvent(interval: $0) }
    }

    init(events: [CalendarEvent]) {
        self.events = events
    }

    func events(in interval: DateInterval) -> [CalendarEvent] { events }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

/// Always gives the same samples; none by default, as when reading is refused.
struct FakeHealthSource: HealthSource {
    var samples = HealthSamples()

    func reading(in interval: DateInterval) -> HealthReading { .samples(samples) }
}

/// Always gives the same forecast; none by default.
struct FakeWeatherSource: WeatherSource {
    var forecast: WeatherCondition?

    func condition(on day: Date, at place: Place) -> WeatherCondition? { forecast }
}

final class TestClock: Sendable {
    private let date: Mutex<Date>

    init(_ date: Date) {
        self.date = Mutex(date)
    }

    var now: Date { date.withLock { $0 } }

    func set(_ newDate: Date) {
        date.withLock { $0 = newDate }
    }
}

/// A permission, the calendar by default, with a fixed answer to the system prompt, which the system asks only once.
/// Counts the prompts.
actor FakePermissionProvider: PermissionProvider {
    nonisolated let permission: Permission
    private var current: PermissionStatus
    private let answer: PermissionStatus
    private(set) var requestCount = 0

    init(_ permission: Permission = .calendar, status: PermissionStatus = .notDetermined, answer: PermissionStatus = .granted) {
        self.permission = permission
        current = status
        self.answer = answer
    }

    func status() -> PermissionStatus { current }

    func request() -> PermissionStatus {
        requestCount += 1
        if current == .notDetermined {
            current = answer
        }
        return current
    }
}

extension PermissionStore {
    /// A permission manager whose Settings button does nothing. Health and notifications are granted unless a provider says otherwise.
    static func fake(_ providers: FakePermissionProvider...) -> PermissionStore {
        let given = providers.isEmpty ? [FakePermissionProvider(status: .granted)] : providers
        let granted = [Permission.health, .notifications]
            .filter { permission in !given.contains { $0.permission == permission } }
            .map { FakePermissionProvider($0, status: .granted) }
        return PermissionStore(providers: given + granted) {}
    }

    /// Waits until the permission sheet shows, at most 2 seconds, so a sheet that never shows ends a test instead of hanging it.
    func untilAsking() async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while !state.isAsking, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        try #require(state.isAsking)
    }
}

/// A language model that always gives the same briefing, and keeps what it was asked.
final class FakeLanguageService: LanguageService {
    private let answer: String
    private let reading: TaskReading?
    private let readRoutine: Routine?
    private let asked = Mutex<[(instructions: String, plan: String)]>([])

    init(briefing: String = "", reading: TaskReading? = nil, routine: Routine? = nil) {
        answer = briefing
        self.reading = reading
        readRoutine = routine
    }

    func taskReading(instructions: String, sentence: String) throws -> TaskReading {
        asked.withLock { $0.append((instructions, sentence)) }
        guard let reading else { throw CocoaError(.featureUnsupported) }
        return reading
    }

    func routine(instructions: String, description: String) throws -> Routine {
        asked.withLock { $0.append((instructions, description)) }
        guard let readRoutine else { throw CocoaError(.featureUnsupported) }
        return readRoutine
    }

    var requests: [(instructions: String, plan: String)] { asked.withLock { $0 } }

    func wording(instructions: String, prompt: String) -> String {
        asked.withLock { $0.append((instructions, prompt)) }
        return answer
    }
}

extension Tag {
    /// The rule comes from what the code does where the spec is silent: Matteo verifies it before it counts as spec.
    @Tag static var toVerify: Self
}

/// Keeps the notifications it is given, as the system would, and counts the times.
actor FakeNotificationScheduler: NotificationScheduler {
    private(set) var replacements: [[LocalNotification]] = []

    func replace(with notifications: [LocalNotification]) {
        replacements.append(notifications)
    }

    /// Waits until the notifications have been replaced `count` times, at most 2 seconds, so a missing replacement ends a test instead of hanging it.
    func untilReplaced(_ count: Int) async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while replacements.count < count, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        try #require(replacements.count >= count)
    }
}
