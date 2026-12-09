import Foundation
import Synchronization
import Testing
@testable import TonyCore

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

actor InMemoryRepository: Repository {
    private var storedTasks: [TonyTask]
    private var storedList: [SchedulerTask] = []
    private var storedLog: [SchedulerTask] = []
    private var storedModes: [Date: DayMode] = [:]
    private var storedRoutine: Routine?
    private(set) var taskReads = 0
    private var fails = false
    private var holdsNextRead = false
    private var heldRead: CheckedContinuation<Void, Never>?

    init(tasks: [TonyTask], routine: Routine? = nil, list: [SchedulerTask] = []) {
        storedTasks = tasks
        storedRoutine = routine
        storedList = list
    }

    func setFails(_ fails: Bool) { self.fails = fails }
    func setLog(_ log: [SchedulerTask]) { storedLog = log }

    /// The next read of the tasks waits until `releaseRead()`.
    func holdNextRead() {
        holdsNextRead = true
    }

    /// Lets the held read go on; when no read is waiting yet, the next one does not wait.
    func releaseRead() {
        holdsNextRead = false
        heldRead?.resume()
        heldRead = nil
    }

    func tasks() async throws -> [TonyTask] {
        taskReads += 1
        if holdsNextRead {
            holdsNextRead = false
            await withCheckedContinuation { heldRead = $0 }
        }
        if fails { throw CocoaError(.fileReadUnknown) }
        return storedTasks
    }

    func save(_ task: TonyTask) { storedTasks.append(task) }
    func deleteTask(id: UUID) { storedTasks.removeAll { $0.id == id } }
    func reorderTasks(_ orderedIDs: [UUID]) {}
    func schedulerTasks() -> [SchedulerTask] { storedList }
    func save(_ schedulerTasks: [SchedulerTask]) { storedList = schedulerTasks }
    func taskLog() -> [SchedulerTask] { storedLog.sorted { ($0.completedAt ?? .distantPast) < ($1.completedAt ?? .distantPast) } }
    func complete(_ task: SchedulerTask) { storedLog.append(task) }
    func undo(_ task: SchedulerTask) { storedLog.removeAll { $0.id == task.id } }
    func dayModes() -> [Date: DayMode] { storedModes }
    func save(_ mode: DayMode?, on day: Date) { storedModes[day] = mode }
    func routine() -> Routine? { storedRoutine }
    func save(_ routine: Routine) { storedRoutine = routine }
    func preferences() -> [Preference] { [] }
    func save(_ preference: Preference) {}

    private(set) var storedNights: [Night] = []
    private(set) var storedWorkoutDays: [WorkoutDay] = []

    func setNights(_ nights: [Night]) { storedNights = nights }
    func setWorkoutDays(_ days: [WorkoutDay]) { storedWorkoutDays = days }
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

/// Gives fixed samples, or fails like Health on a locked iPhone, or is unavailable; keeps the intervals it was asked for.
final class FakeHealthSource: HealthSource {
    private let given: HealthSamples
    private let fails: Bool
    private let isAvailable: Bool
    private let asked = Mutex<[DateInterval]>([])

    init(samples: HealthSamples = HealthSamples(), fails: Bool = false, isAvailable: Bool = true) {
        given = samples
        self.fails = fails
        self.isAvailable = isAvailable
    }

    var intervals: [DateInterval] { asked.withLock { $0 } }

    func reading(in interval: DateInterval) throws -> HealthReading {
        asked.withLock { $0.append(interval) }
        if fails { throw CocoaError(.fileReadNoPermission) }
        return isAvailable ? .samples(given) : .unavailable
    }
}

/// Answers with a fixed forecast, and counts how often it is asked.
final class FakeWeatherSource: WeatherSource {
    private let forecast: WeatherCondition?
    private let readCount = Mutex(0)

    init(forecast: WeatherCondition?) {
        self.forecast = forecast
    }

    var reads: Int { readCount.withLock { $0 } }

    func condition(on day: Date, at place: Place) -> WeatherCondition? {
        readCount.withLock { $0 += 1 }
        return forecast
    }
}

/// Saturday 7 November 2026 at 8:00 unless told otherwise, with two tasks due and an empty calendar unless given others.
struct Setup {
    let clock: TestClock
    let repository: InMemoryRepository
    let calendarSource: FakeCalendarSource
    let weatherSource: FakeWeatherSource
    let healthSource: FakeHealthSource
    let coordinator: SchedulerCoordinator
    let tasks: [TonyTask]

    /// `plantsNeed` is the only weather the first task can be done in.
    init(
        routine: Routine? = nil,
        access: PermissionStatus = .granted,
        forecast: WeatherCondition? = nil,
        plantsNeed: Set<WeatherCondition> = [],
        day: Int = 7,
        hour: Int = 8,
        health: FakeHealthSource = FakeHealthSource(),
        configuration: SchedulerConfiguration? = nil,
        tasks given: [TonyTask]? = nil,
        list: [SchedulerTask] = [],
        events: [CalendarEvent] = []
    ) throws {
        tasks = try given ?? [
            Fixtures.task(1, "Plants", rank: 0, requirements: Requirements(neededWeather: plantsNeed)),
            Fixtures.task(2, "Vacuum", rank: 1)
        ]
        let clock = TestClock(try Fixtures.november(day, hour: hour))
        self.clock = clock
        repository = InMemoryRepository(tasks: tasks, routine: routine, list: list)
        calendarSource = FakeCalendarSource(events: events, access: access)
        weatherSource = FakeWeatherSource(forecast: forecast)
        healthSource = health
        coordinator = SchedulerCoordinator(
            repository: repository,
            calendarSource: calendarSource,
            weatherSource: weatherSource,
            healthSource: health,
            calendar: Fixtures.calendar,
            configuration: try configuration ?? Fixtures.configuration()
        ) { clock.now }
    }

    func current() async throws -> PlannedDay {
        try #require(await coordinator.current)
    }
}

extension SchedulerTask {
    /// The item an action is given for the task.
    var planItem: DayPlan.Item {
        DayPlan.Item(schedulerTaskID: id, taskID: taskID, stepID: subtaskID, interval: interval, reason: .earliestFit)
    }
}

extension Setup {
    /// The undone tasks of the task, by time, as the coordinator publishes them.
    func undone(of taskID: UUID) async throws -> [SchedulerTask] {
        try await current().scheduled.filter { $0.taskID == taskID }
    }

    /// The scheduler list as kept: every undone task, set by set.
    func kept() async -> [SchedulerTask] {
        await repository.schedulerTasks().flattened
    }
}

// MARK: Checking subtasks

@Test func aSubtaskCheckedDoneHasTheTimeLeavesTheListAndIsInTheLog() async throws {
    // Sheet row 21
    let setup = try Setup()
    await setup.coordinator.start()
    let plants = try #require(try await setup.undone(of: setup.tasks[0].id).first)

    try await setup.coordinator.record(.done, on: plants.planItem)

    let log = await setup.repository.taskLog()
    #expect(log.map(\.id) == [plants.id])
    #expect(log.first?.completedAt == setup.clock.now)
    #expect(await setup.kept().map(\.id).contains(plants.id) == false)
}

@Test func aDoneSubtaskUncheckedLeavesTheLogAndIsBackInTheListAtItsTime() async throws {
    // Sheet row 22
    let laundry = try Fixtures.dueLaundry()
    let setup = try Setup(routine: Fixtures.routine(), day: 2, tasks: [laundry])
    await setup.coordinator.start()
    let load = try #require(try await setup.undone(of: laundry.id).first)
    try await setup.coordinator.record(.done, on: load.planItem)

    try await setup.coordinator.uncheck(try #require(await setup.repository.taskLog().first))

    let back = try #require(await setup.kept().first { $0.id == load.id })
    #expect(await setup.repository.taskLog().isEmpty)
    #expect(back.scheduledAt == load.scheduledAt)
    #expect(back.completedAt == nil)
}

/// Laundry on Monday 2 November, with its first two steps done.
private func laundryWithLoadAndMoveDone() async throws -> (setup: Setup, laundry: TonyTask) {
    let laundry = try Fixtures.dueLaundry()
    let setup = try Setup(routine: Fixtures.routine(), day: 2, tasks: [laundry])
    await setup.coordinator.start()
    for _ in 0..<2 {
        try await setup.coordinator.record(.done, on: try #require(try await setup.undone(of: laundry.id).first).planItem)
    }
    return (setup, laundry)
}

private func logEntry(of step: Int, in setup: Setup, _ laundry: TonyTask) async throws -> SchedulerTask {
    try #require(await setup.repository.taskLog().first { $0.subtaskID == laundry.steps[step].id })
}

@Test func aSubtaskCannotBeUncheckedWhileALaterSubtaskOfItsTaskIsDone() async throws {
    // Sheet row 7 (a)
    let (setup, laundry) = try await laundryWithLoadAndMoveDone()
    let logBefore = await setup.repository.taskLog()
    let listBefore = await setup.kept()

    await #expect(throws: SchedulerRefusal.laterStepDone) {
        try await setup.coordinator.uncheck(try await logEntry(of: 0, in: setup, laundry))
    }

    #expect(await setup.repository.taskLog() == logBefore)
    #expect(await setup.kept() == listBefore)
}

@Test func subtasksUncheckedFromTheLastDoneBackwardsAreEachAllowed() async throws {
    // Sheet row 7 (b)
    let (setup, laundry) = try await laundryWithLoadAndMoveDone()

    try await setup.coordinator.uncheck(try await logEntry(of: 1, in: setup, laundry))
    try await setup.coordinator.uncheck(try await logEntry(of: 0, in: setup, laundry))

    #expect(await setup.repository.taskLog().isEmpty)
    #expect(await setup.kept().map(\.subtaskID) == laundry.steps.map(\.id))
}

@Test func theLastSubtaskUncheckedWhileTheNextSetHasStartedKeepsTheNextSetAsItIs() async throws {
    // Sheet row 7 (c)
    let (setup, laundry) = try await laundryWithLoadAndMoveDone()
    try await setup.coordinator.record(.done, on: try #require(try await setup.undone(of: laundry.id).first).planItem)
    let nextLoad = try #require(await setup.kept().first { $0.subtaskID == laundry.steps[0].id })
    try await setup.coordinator.record(.done, on: nextLoad.planItem)
    let nextSetBefore = await setup.kept()
    let fold = try await logEntry(of: 2, in: setup, laundry)

    try await setup.coordinator.uncheck(fold)

    let kept = await setup.kept()
    #expect(kept.contains { $0.id == fold.id && $0.completedAt == nil })
    #expect(nextSetBefore.allSatisfy { next in kept.contains(next) })
    #expect(await setup.repository.taskLog().contains { $0.id == nextLoad.id })
    #expect(await setup.repository.taskLog().contains { $0.id == fold.id } == false)
}

@Test func theLastSubtaskUncheckedDeletesTheNextSetAndIsBackAtItsTime() async throws {
    // Sheet row 23
    let plants = try Fixtures.task(1, "Plants")
    let setup = try Setup(tasks: [plants])
    await setup.coordinator.start()
    let planned = try #require(try await setup.undone(of: plants.id).first)
    try await setup.coordinator.record(.done, on: planned.planItem)
    let next = await setup.kept()
    #expect(next.count == 1 && next[0].id != planned.id)

    try await setup.coordinator.uncheck(try #require(await setup.repository.taskLog().first))

    let kept = await setup.kept()
    #expect(kept.map(\.id) == [planned.id])
    #expect(kept.first?.scheduledAt == planned.scheduledAt)
    #expect(kept.first?.completedAt == nil)
    #expect(await setup.repository.taskLog().isEmpty)
}

@Test func deletingATaskRemovesItsUndoneSetAndKeepsItsLogEntries() async throws {
    // Sheet row 27
    let plants = try Fixtures.task(1, "Plants")
    let setup = try Setup(tasks: [plants])
    let entries = try (2...4).map { Fixtures.done(taskID: plants.id, at: try Fixtures.november($0, hour: 18)) }
    await setup.repository.setLog(entries)
    await setup.coordinator.start()
    #expect(await setup.kept().count == 1)

    await setup.repository.deleteTask(id: plants.id)
    await setup.coordinator.tasksChanged()

    #expect(await setup.kept().isEmpty)
    #expect(await setup.repository.taskLog().map(\.id) == entries.map(\.id))
}
