import Foundation
import Synchronization
import Testing
@testable import TonyCore

private final class TestClock: Sendable {
    private let date: Mutex<Date>

    init(_ date: Date) {
        self.date = Mutex(date)
    }

    var now: Date { date.withLock { $0 } }

    func set(_ newDate: Date) {
        date.withLock { $0 = newDate }
    }
}

private actor InMemoryRepository: Repository {
    private var storedTasks: [TonyTask]
    private var storedCompletions: [Completion] = []
    private var storedRoutine: Routine?
    private(set) var taskReads = 0
    private var fails = false
    private var holdsNextRead = false
    private var heldRead: CheckedContinuation<Void, Never>?

    init(tasks: [TonyTask], routine: Routine? = nil) {
        storedTasks = tasks
        storedRoutine = routine
    }

    func setFails(_ fails: Bool) { self.fails = fails }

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
    func completions() -> [Completion] { storedCompletions }
    func save(_ completion: Completion) { storedCompletions.append(completion) }
    func deleteCompletions(ids: Set<UUID>) { storedCompletions.removeAll { ids.contains($0.id) } }
    func routine() -> Routine? { storedRoutine }
    func save(_ routine: Routine) { storedRoutine = routine }
    func preferences() -> [Preference] { [] }
    func save(_ preference: Preference) {}

    private(set) var storedPlan: SavedPlan?

    func savedPlan() -> SavedPlan? { storedPlan }
    func save(_ plan: SavedPlan) { storedPlan = plan }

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
private final class FakeHealthSource: HealthSource {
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
private final class FakeWeatherSource: WeatherSource {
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

/// Saturday 7 November 2026 at 8:00, with two tasks due and an empty calendar.
private struct Setup {
    let clock: TestClock
    let repository: InMemoryRepository
    let calendarSource: FakeCalendarSource
    let weatherSource: FakeWeatherSource
    let healthSource: FakeHealthSource
    let coordinator: PlanCoordinator
    let tasks: [TonyTask]

    /// `plantsNeed` is the only weather the first task can be done in.
    init(
        routine: Routine? = nil,
        access: PermissionStatus = .granted,
        forecast: WeatherCondition? = nil,
        plantsNeed: Set<WeatherCondition> = [],
        day: Int = 7,
        health: FakeHealthSource = FakeHealthSource(),
        configuration: PlannerConfiguration? = nil
    ) throws {
        tasks = [
            try Fixtures.task(1, "Plants", rank: 0, requirements: Requirements(neededWeather: plantsNeed)),
            try Fixtures.task(2, "Vacuum", rank: 1),
        ]
        let clock = TestClock(try Fixtures.november(day, hour: 8))
        self.clock = clock
        repository = InMemoryRepository(tasks: tasks, routine: routine)
        calendarSource = FakeCalendarSource(access: access)
        weatherSource = FakeWeatherSource(forecast: forecast)
        healthSource = health
        coordinator = PlanCoordinator(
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

@Test func startingPublishesAPlanForTheDay() async throws {
    let setup = try Setup()
    var plans = await setup.coordinator.plans().makeAsyncIterator()

    await setup.coordinator.start()

    let planned = try #require(await plans.next())
    #expect(planned.plan.items.map(\.taskID) == setup.tasks.map(\.id))
    #expect(planned.plannedAt == (try Fixtures.november(7, hour: 8)))
    #expect(planned == (try await setup.current()))
}

@Test func aNewSubscriberGetsTheLatestPlanRightAway() async throws {
    let setup = try Setup()
    await setup.coordinator.start()

    var plans = await setup.coordinator.plans().makeAsyncIterator()

    #expect(await plans.next() == (try await setup.current()))
}

@Test func theStandardRoutineIsUsedUntilOneIsSaved() async throws {
    let withoutRoutine = try Setup(day: 3)
    await withoutRoutine.coordinator.start()
    #expect(try await withoutRoutine.current().context.blocks.allSatisfy { $0.location == .home })

    let withRoutine = try Setup(routine: Fixtures.routine(), day: 3)
    await withRoutine.coordinator.start()
    #expect(try await withRoutine.current().context.blocks.allSatisfy { $0.location == .office })
}

@Test func recordingDoneYieldsAPlanWithoutThatTask() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    let first = try #require(try await setup.current().plan.items.first)

    try await setup.coordinator.record(.done, on: first)

    #expect(try await setup.current().plan.items.map(\.taskID) == [setup.tasks[1].id])
    #expect(try await setup.current().completions.contains { $0.taskID == first.taskID && $0.outcome == .done })
}

@Test func uncheckingTheLastStepTakesBackItsDoneAndTheTasksAndPlansItAgain() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    let first = try #require(try await setup.current().plan.items.first)
    try await setup.coordinator.record(.done, on: first)
    let stepDone = try #require(try await setup.current().completions.first { $0.stepID == first.stepID })

    try await setup.coordinator.uncheck(stepDone)

    #expect(try await setup.current().completions.isEmpty)
    #expect(try await setup.current().plan.items.map(\.stepID).contains(first.stepID))
}

@Test func uncheckingAStepLeavesTheOtherAnswersOfTheTask() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    let first = try #require(try await setup.current().plan.items.first)
    let second = try #require(try await setup.current().plan.items.first { $0.taskID != first.taskID })
    try await setup.coordinator.record(.done, on: first)
    try await setup.coordinator.record(.done, on: second)
    let firstDone = try #require(try await setup.current().completions.first { $0.stepID == first.stepID })

    try await setup.coordinator.uncheck(firstDone)

    #expect(try await setup.current().completions.map(\.taskID) == [second.taskID, second.taskID])
}

@Test func aCalendarChangeYieldsANewPlan() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    var plans = await setup.coordinator.plans().makeAsyncIterator()
    _ = await plans.next()

    let meeting = DateInterval(start: try Fixtures.november(7, hour: 8), duration: 3600)
    setup.calendarSource.replaceEvents([CalendarEvent(interval: meeting)])

    let planned = try #require(await plans.next())
    #expect(planned.context.blocks.filter { $0.availability == .busy }.map(\.interval) == [meeting])
    #expect(planned.plan.items.first?.interval.start == meeting.end)
}

@Test func comingBackLaterKeepsTheDaysPlan() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    let morning = try await setup.current().plan

    setup.clock.set(try Fixtures.november(7, hour: 14))
    await setup.coordinator.refresh()

    #expect(try await setup.current().plan == morning)
    #expect(await setup.repository.storedPlan?.pinned.map(\.interval) == morning.items.map(\.interval))
}

// MARK: The day's plan

@Test func aNewDayWithUncheckedTasksWaitsForYesterdaysAnswer() async throws {
    let setup = try Setup()
    await setup.coordinator.start()

    setup.clock.set(try Fixtures.november(8, hour: 8))
    await setup.coordinator.refresh()
    let waiting = try await setup.current()
    try await setup.coordinator.answerYesterday(done: [setup.tasks[0].id])
    let planned = try await setup.current()
    let yesterday = try Fixtures.november(7)

    #expect(waiting.unchecked.map(\.id) == setup.tasks.map(\.id))
    #expect(planned.unchecked.isEmpty)
    // Plants counts as done yesterday, so it is not due again; the vacuum is.
    #expect(planned.plan.items.map(\.taskID) == [setup.tasks[1].id])
    #expect(planned.completions.contains { $0.taskID == setup.tasks[0].id && $0.stepID == nil && Fixtures.calendar.isDate($0.date, inSameDayAs: yesterday) })
}

@Test func whileYesterdaysListWaitsTheWeekIsPlannedAsIfItsTasksWereNotDoneAndNothingIsSaved() async throws {
    let setup = try Setup()
    await setup.coordinator.start()

    setup.clock.set(try Fixtures.november(8, hour: 8))
    await setup.coordinator.refresh()
    let waiting = try await setup.current()

    #expect(!waiting.unchecked.isEmpty)
    #expect(waiting.week.days.count == 7)
    #expect(Set(waiting.week.days.flatMap(\.plan.items).map(\.taskID)) == Set(setup.tasks.map(\.id)))
    #expect(await setup.repository.storedPlan?.day == (try Fixtures.november(7)))
}

@Test func aNewDayWithNothingLeftFromYesterdayIsPlannedRightAway() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    for item in try await setup.current().plan.items {
        try await setup.coordinator.record(.done, on: item)
    }

    setup.clock.set(try Fixtures.november(8, hour: 8))
    await setup.coordinator.refresh()

    #expect(try await setup.current().unchecked.isEmpty)
    #expect(await setup.repository.storedPlan?.day == (try Fixtures.november(8)))
}

@Test func laterMovesOnlyThatTask() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    let before = try await setup.current().plan.items
    let first = try #require(before.first)

    try await setup.coordinator.record(.later, on: first)
    let after = try await setup.current().plan.items

    #expect(after.first { $0.taskID == first.taskID }?.interval.start != first.interval.start)
    #expect(after.filter { $0.taskID != first.taskID } == before.filter { $0.taskID != first.taskID }.map { item in
        var item = item
        item.charge = after.first { $0.stepID == item.stepID }?.charge
        return item
    })
}

@Test func notTodayMovesTheTaskToALaterDay() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    let first = try #require(try await setup.current().plan.items.first)

    try await setup.coordinator.record(.notToday, on: first)
    let week = try await setup.current().week

    #expect(!week.days[0].plan.items.contains { $0.taskID == first.taskID })
    #expect(week.days.dropFirst().contains { day in day.plan.items.contains { $0.taskID == first.taskID } })
}

@Test func aCalendarChangeOnALaterDayPlansTheNextDaysAgain() async throws {
    let setup = try Setup()
    let meal = try mealPrep()
    await setup.repository.save(meal)
    await setup.coordinator.start()
    #expect(try await setup.current().week.days[1].plan.items.contains { $0.taskID == meal.id })

    // Sunday is taken all day.
    let sunday = DateInterval(start: try Fixtures.november(8), end: try Fixtures.november(9))
    setup.calendarSource.replaceEvents([CalendarEvent(interval: sunday, title: "Trip")])
    await setup.coordinator.calendarChanged()

    #expect(try await !setup.current().week.days[1].plan.items.contains { $0.taskID == meal.id })
}

@Test func openingTheAppPlansTheNextDaysAgain() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    let meal = try mealPrep()
    // A task saved without telling the coordinator, as another process would.
    await setup.repository.save(meal)

    await setup.coordinator.refresh()

    #expect(try await setup.current().week.days[1].plan.items.contains { $0.taskID == meal.id })
}

@Test func notTodaySlidesTheTaskToTomorrowFirstInLine() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    let first = try #require(try await setup.current().plan.items.first)

    try await setup.coordinator.record(.notToday, on: first)
    let tomorrow = try await setup.current().week.days[1].plan.items

    #expect(tomorrow.first?.taskID == first.taskID)
}

@Test func aCalendarChangeMovesOnlyTheTasksThatClash() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    let before = try await setup.current().plan.items
    let first = try #require(before.first)
    let second = try #require(before.last)

    setup.calendarSource.replaceEvents([CalendarEvent(interval: first.interval, title: "Dentist")])
    await setup.coordinator.calendarChanged()
    let after = try await setup.current()

    #expect(after.events.map(\.title) == ["Dentist"])
    #expect(after.plan.items.first { $0.taskID == first.taskID }.map { !$0.interval.overlaps(first.interval) } == true)
    #expect(after.plan.items.first { $0.taskID == second.taskID }?.interval == second.interval)
}

@Test func theMeetingsOfEachPlannedDayReachThePlanWithTheirCalendarColour() async throws {
    let setup = try Setup()
    let blue = CalendarEvent.Colour(red: 0.1, green: 0.7, blue: 0.97)
    let today = CalendarEvent(interval: DateInterval(start: try Fixtures.november(7, hour: 10), duration: 1800), title: "Daily scrum", calendarColour: blue)
    let thursday = CalendarEvent(interval: DateInterval(start: try Fixtures.november(12, hour: 10), duration: 1800), title: "Weekly sync")
    let afterTheWeek = CalendarEvent(interval: DateInterval(start: try Fixtures.november(14, hour: 10), duration: 1800), title: "Too far")
    setup.calendarSource.replaceEvents([today, thursday, afterTheWeek])

    await setup.coordinator.start()

    #expect(try await setup.current().events == [today, thursday])
}

/// Signals once the expected number of requests has arrived.
private final class Arrivals: Sendable {
    private let count = Mutex(0)
    private let expected: Int
    let all: AsyncStream<Void>
    private let continuation: AsyncStream<Void>.Continuation

    init(expected: Int) {
        self.expected = expected
        (all, continuation) = AsyncStream.makeStream(of: Void.self)
    }

    func arrive() {
        if count.withLock({ count in
            count += 1
            return count
        }) == expected {
            continuation.finish()
        }
    }
}

extension PlanCoordinator {
    /// Counts the request, then makes it, in one turn of the coordinator: once counted, the request has arrived.
    fileprivate func refresh(counting arrivals: Arrivals) async {
        arrivals.arrive()
        await refresh()
    }
}

@Test func rapidEventsDoNotPlanOncePerEvent() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    let readsBefore = await setup.repository.taskReads
    let arrivals = Arrivals(expected: 25)
    await setup.repository.holdNextRead()

    await withTaskGroup(of: Void.self) { group in
        for _ in 0..<25 {
            group.addTask { await setup.coordinator.refresh(counting: arrivals) }
        }
        // The first plan waits until every request has arrived, so they all arrive while it is being made.
        for await _ in arrivals.all {}
        await setup.repository.releaseRead()
    }

    let passes = await setup.repository.taskReads - readsBefore
    #expect((1...2).contains(passes))
}

@Test func withoutCalendarAccessTheDayIsPlannedWithNoBusyTime() async throws {
    let setup = try Setup(access: .denied)
    setup.calendarSource.replaceEvents([CalendarEvent(interval: DateInterval(start: try Fixtures.november(7, hour: 8), duration: 3600))])

    await setup.coordinator.start()

    #expect(try await setup.current().context.blocks.allSatisfy { $0.availability != .busy })
    #expect(try await setup.current().plan.items.count == 2)
}

@Test func aStoreFailureKeepsThePreviousPlan() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    let before = try await setup.current()

    await setup.repository.setFails(true)
    setup.clock.set(try Fixtures.november(7, hour: 14))
    await setup.coordinator.refresh()

    #expect(try await setup.current() == before)
}

@Test(arguments: [
    (WeatherCondition?.some(.rain), false),
    (.thunder, false),
    (.clear, true),
    (.fair, true),
    (nil, true),
])
func theDaysWeatherDecidesWhetherATaskThatNeedsSomeIsPlanned(forecast: WeatherCondition?, isPlanned: Bool) async throws {
    let setup = try Setup(routine: Fixtures.routineWithPlace, forecast: forecast, plantsNeed: [.clear, .fair])

    await setup.coordinator.start()

    let planned = try await setup.current()
    #expect(planned.context.conditions.weather == forecast)
    #expect(planned.plan.items.contains { $0.taskID == setup.tasks[0].id } == isPlanned)
    #expect(planned.plan.items.contains { $0.taskID == setup.tasks[1].id })
}

@Test func theWeatherIsReadOnlyWhenATaskNeedsSome() async throws {
    let setup = try Setup(routine: Fixtures.routineWithPlace, forecast: .rain)

    await setup.coordinator.start()

    #expect(setup.weatherSource.reads == 0)
    #expect(try await setup.current().context.conditions.weather == nil)
}

@Test func theWeatherIsReadOnlyWhenAPlaceIsSaved() async throws {
    let setup = try Setup(forecast: .rain, plantsNeed: [.clear])

    await setup.coordinator.start()

    #expect(setup.weatherSource.reads == 0)
    #expect(try await setup.current().plan.items.contains { $0.taskID == setup.tasks[0].id })
}

@Test func aNewTaskJoinsTheNextDaysAndTodayOnlyWhenItsDeadlineIsToday() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    let today = try await setup.current().plan
    let passport = try Fixtures.task(3, "Passport", rank: 2, cadence: nil, mustHappenBy: try Fixtures.november(7))
    let sheets = try Fixtures.task(4, "Sheets", rank: 3, cadence: .every(1, .week))

    await setup.repository.save(passport)
    await setup.repository.save(sheets)
    await setup.coordinator.tasksChanged()
    let week = try await setup.current().week

    #expect(week.days[0].plan.items.contains { $0.taskID == passport.id })
    #expect(!week.days[0].plan.items.contains { $0.taskID == sheets.id })
    #expect(week.days.dropFirst().contains { day in day.plan.items.contains { $0.taskID == sheets.id } })
    #expect(today.items.allSatisfy { item in week.days[0].plan.items.contains { $0.stepID == item.stepID } })
}

// MARK: What each change leaves alone

@Test func doneCountsInTheNextDaysThatArePlannedAgain() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    let first = try #require(try await setup.current().plan.items.first)

    try await setup.coordinator.record(.done, on: first)
    let week = try await setup.current().week

    // Every 5 days: done on the 7th, it is due again on the 12th, day 5 of the week.
    let next = week.days.indices.dropFirst().first { week.days[$0].plan.items.contains { $0.taskID == first.taskID } }
    #expect((next ?? .max) >= 5)
}

@Test(.tags(.toVerify)) func aClashingTaskThatNoLongerFitsTodayLeavesToday() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    let before = try await setup.current().week

    let allDay = DateInterval(start: try Fixtures.november(7, hour: 8), end: try Fixtures.november(7, hour: 23))
    setup.calendarSource.replaceEvents([CalendarEvent(interval: allDay, title: "Wedding")])
    await setup.coordinator.calendarChanged()
    let after = try await setup.current().week

    #expect(!before.days[0].plan.items.isEmpty)
    #expect(after.days[0].plan.items.isEmpty)
}

@Test func withoutYesterdaysSavedPlanTodayIsPlannedWithoutAsking() async throws {
    let setup = try Setup(day: 8)

    await setup.coordinator.start()

    #expect(try await setup.current().unchecked.isEmpty)
    #expect(try await !setup.current().plan.items.isEmpty)
}

// MARK: Add an existing task

/// Due only on Sundays, from Sunday 8 November: planned on a later day, not today.
private func mealPrep(windows: Set<Window> = [], effort: Effort = Effort(), hours: Double = 0.5) throws -> TonyTask {
    let step = Step(id: try Fixtures.identifier(900), name: "Meal prep", duration: hours * 3600, requirements: Requirements(windows: windows))
    var task = try Fixtures.task(9, "Meal prep", rank: 2, cadence: .every(1, .day), requirements: Requirements(weekdays: [.sunday]), steps: [step])
    task.createdAt = try Fixtures.november(8)
    task.effort = effort
    return task
}

private func plannedToday(_ taskID: UUID, in planned: PlannedDay) -> [DayPlan.Item] {
    planned.week.days[0].plan.items.filter { $0.taskID == taskID }
}

@Test func anAddedTaskTakesTodaysFirstFreeSlotAndStaysOnItsUsualDay() async throws {
    let setup = try Setup()
    let task = try mealPrep()
    await setup.repository.save(task)
    await setup.coordinator.start()
    let before = try await setup.current()
    #expect(before.week.days.dropFirst().contains { $0.plan.items.contains { $0.taskID == task.id } })

    await setup.coordinator.addToToday(task.id)
    let after = try await setup.current()

    let added = try #require(plannedToday(task.id, in: after).first)
    let others = after.plan.items.filter { $0.taskID != task.id }
    #expect(after.week.days.dropFirst().contains { $0.plan.items.contains { $0.taskID == task.id } })
    #expect(added.interval.start == others.map(\.interval.end).max())
    #expect(others == before.plan.items)
}

@Test func aStepMovedByHandToADayTheTaskDoesNotAllowStaysThere() async throws {
    let setup = try Setup()
    let task = try mealPrep()
    await setup.repository.save(task)
    await setup.coordinator.start()
    let sunday = 1
    let tuesday = try Fixtures.november(10, hour: 18)

    await setup.coordinator.move(try await item(of: task.id, onDay: sunday, in: setup), to: tuesday)
    await setup.coordinator.refresh()

    #expect(try await items(of: task.id, onDay: sunday, in: setup).isEmpty)
    #expect(try await item(of: task.id, onDay: 3, in: setup).interval.start == tuesday)
}

@Test func anAddedTaskTakesTheFirstSlotThatFitsItsWindows() async throws {
    let setup = try Setup()
    let task = try mealPrep(windows: [.evening])
    await setup.repository.save(task)
    await setup.coordinator.start()

    await setup.coordinator.addToToday(task.id)

    #expect(plannedToday(task.id, in: try await setup.current()).first?.interval.start == (try Fixtures.november(7, hour: 17)))
}

@Test func anAddedTaskWithNoSlotInItsWindowsTakesTheFirstFreeSlot() async throws {
    let setup = try Setup()
    let task = try mealPrep(windows: [.evening])
    let evening = DateInterval(start: try Fixtures.november(7, hour: 17), end: try Fixtures.november(7, hour: 23))
    setup.calendarSource.replaceEvents([CalendarEvent(interval: evening, title: "Wedding")])
    await setup.repository.save(task)
    await setup.coordinator.start()

    await setup.coordinator.addToToday(task.id)
    let planned = try await setup.current()

    let added = try #require(plannedToday(task.id, in: planned).first)
    let eight = try Fixtures.november(7, hour: 8)
    let firstFree = planned.plan.items.filter { $0.taskID != task.id }.map(\.interval.end).max() ?? eight
    #expect(added.interval.start == firstFree)
}

@Test func anAddedTaskCountsInTheForecastEvenOverBudget() async throws {
    let setup = try Setup()
    let task = try mealPrep(effort: Effort(physical: .hard, mental: .demanding, feeling: .stressful), hours: 6)
    await setup.repository.save(task)
    await setup.coordinator.start()
    let before = try await setup.current().plan

    await setup.coordinator.addToToday(task.id)
    let after = try await setup.current().plan

    let added = try #require(after.items.first { $0.taskID == task.id })
    let lastBefore = try #require(before.items.last)
    let lastAfter = try #require(after.items.first { $0.stepID == lastBefore.stepID })
    #expect(added.charge != nil)
    #expect((lastAfter.charge ?? 100) <= (lastBefore.charge ?? 100))
}

@Test func doneRightAfterAddingCountsTheTaskDoneNowAndTakesItOffThePlan() async throws {
    let setup = try Setup()
    let task = try mealPrep()
    await setup.repository.save(task)
    await setup.coordinator.start()
    await setup.coordinator.addToToday(task.id)
    setup.clock.set(try Fixtures.november(7, hour: 8, minute: 5))

    try await setup.coordinator.markDone(task.id)
    let planned = try await setup.current()

    let now = try Fixtures.november(7, hour: 8, minute: 5)
    #expect(plannedToday(task.id, in: planned).isEmpty)
    #expect(planned.completions.contains { $0.taskID == task.id && $0.stepID == nil && $0.outcome == .done && $0.date == now })
    #expect(planned.completions.contains { $0.taskID == task.id && $0.stepID == task.steps[0].id && $0.outcome == .done && $0.date == now })
}

@Test func doneFromTheTasksListCountsTheTaskDoneNowEvenBeforeTheFirstPlan() async throws {
    let setup = try Setup()
    let task = setup.tasks[1]

    try await setup.coordinator.markDone(task.id)

    let now = try Fixtures.november(7, hour: 8)
    let completions = await setup.repository.completions()
    #expect(completions.contains { $0.taskID == task.id && $0.stepID == nil && $0.outcome == .done && $0.date == now })
    #expect(completions.contains { $0.taskID == task.id && $0.stepID == task.steps[0].id && $0.outcome == .done && $0.date == now })
}

// MARK: Day modes

/// The index of the first day after today that holds the task; nil when none does.
private func firstLaterDay(of taskID: UUID, in planned: PlannedDay) -> Int? {
    planned.week.days.indices.dropFirst().first { planned.week.days[$0].plan.items.contains { $0.taskID == taskID } }
}

private func taskIDsToday(_ planned: PlannedDay) -> Set<UUID> {
    Set(planned.plan.items.map(\.taskID))
}

/// No floor and no evening reserve: every due task fits today, so only the day mode decides.
private func lenient() throws -> PlannerConfiguration {
    var configuration = try Fixtures.configuration()
    configuration.energy.minimumChargePercent = 0
    configuration.energy.minimumBedtimeChargePercent = 0
    return configuration
}

/// Plants and Vacuum (30 min), then four tasks of 2.5 hours and no effort ranked after them, on a free Saturday:
/// 16 hours free between waking and bedtime, so half is 8 hours.
private func busySaturday() throws -> (setup: Setup, tasks: [TonyTask]) {
    let setup = try Setup(configuration: lenient())
    let longer = try (3...6).map { number in
        var task = try Fixtures.task(number, "Task \(number)", rank: number, steps: [Step(id: try Fixtures.identifier(number * 100), name: "Task \(number)", duration: 150 * 60)])
        task.effort = Effort(physical: .none, mental: .none, feeling: .neutral)
        return task
    }
    return (setup, setup.tasks + longer)
}

@Test func skipTodayKeepsOnlyTheTasksWithADeadlineAndMovesTheOthersToALaterDay() async throws {
    let setup = try Setup()
    let passport = try Fixtures.task(3, "Passport", cadence: nil, mustHappenBy: try Fixtures.november(7))
    await setup.repository.save(passport)
    await setup.coordinator.start()
    let before = try await setup.current()
    #expect(taskIDsToday(before) == Set(setup.tasks.map(\.id) + [passport.id]))

    await setup.coordinator.setMode(.skip)
    let after = try await setup.current()

    #expect(after.mode == .skip)
    #expect(taskIDsToday(after) == [passport.id])
    #expect(before.week.days[1].plan.items.isEmpty)
    for task in setup.tasks {
        #expect(firstLaterDay(of: task.id, in: after) == 1)
    }
}

@Test func keepTodayLighterKeepsTasksByScoreUntilHalfTheDaysFreeTimeIsFull() async throws {
    let (setup, tasks) = try busySaturday()
    for task in tasks.dropFirst(2) {
        await setup.repository.save(task)
    }
    await setup.coordinator.start()
    #expect(taskIDsToday(try await setup.current()) == Set(tasks.map(\.id)))

    await setup.coordinator.setMode(.lighter)
    let after = try await setup.current()

    // 0.5 + 0.5 + 2.5 + 2.5 hours fill 6 of the 8 hours; a fifth task would not fit.
    #expect(after.mode == .lighter)
    #expect(taskIDsToday(after) == Set(tasks.prefix(4).map(\.id)))
    for task in tasks.dropFirst(4) {
        #expect(firstLaterDay(of: task.id, in: after) == 1)
    }
}

@Test func aTaskDoneTodayCountsTowardTheHalfOfKeepTodayLighter() async throws {
    let (setup, tasks) = try busySaturday()
    for task in tasks.dropFirst(2) {
        await setup.repository.save(task)
    }
    // Task 3 was done before 8:00: its 2.5 hours count, so only 5.5 of the 8 hours are left.
    let doneAt = try Fixtures.november(7, hour: 7, minute: 55)
    await setup.repository.save(Completion(id: UUID(), taskID: tasks[2].id, stepID: tasks[2].steps[0].id, date: doneAt, outcome: .done))
    await setup.repository.save(Completion(id: UUID(), taskID: tasks[2].id, date: doneAt, outcome: .done))
    await setup.coordinator.start()

    await setup.coordinator.setMode(.lighter)

    #expect(taskIDsToday(try await setup.current()) == Set([tasks[0], tasks[1], tasks[3]].map(\.id)))
}

@Test func undoRestoresThePlanFromBeforeTheMode() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    let before = try await setup.current()

    await setup.coordinator.setMode(.skip)
    await setup.coordinator.setMode(nil)
    let after = try await setup.current()

    #expect(after.mode == nil)
    #expect(after.week == before.week)
}

@Test func undoLeavesOutWhatWasDoneSinceAndKeepsWhatWasAdded() async throws {
    let setup = try Setup()
    let passport = try Fixtures.task(3, "Passport", cadence: nil, mustHappenBy: try Fixtures.november(7))
    let meal = try mealPrep()
    await setup.repository.save(passport)
    await setup.repository.save(meal)
    await setup.coordinator.start()

    await setup.coordinator.setMode(.skip)
    let passportItem = try #require(try await setup.current().plan.items.first { $0.taskID == passport.id })
    try await setup.coordinator.record(.done, on: passportItem)
    await setup.coordinator.addToToday(meal.id)
    await setup.coordinator.setMode(nil)

    #expect(taskIDsToday(try await setup.current()) == Set(setup.tasks.map(\.id) + [meal.id]))
}

@Test func turningTheOtherModeOnReplacesTheFirstAndUndoStillRestoresTheOriginalPlan() async throws {
    let (setup, tasks) = try busySaturday()
    let (fresh, _) = try busySaturday()
    for task in tasks.dropFirst(2) {
        await setup.repository.save(task)
        await fresh.repository.save(task)
    }
    await setup.coordinator.start()
    await fresh.coordinator.start()
    let original = try await setup.current()
    await fresh.coordinator.setMode(.lighter)

    await setup.coordinator.setMode(.skip)
    await setup.coordinator.setMode(.lighter)
    let swapped = try await setup.current()
    await setup.coordinator.setMode(nil)

    #expect(swapped.mode == .lighter)
    #expect(taskIDsToday(swapped) == taskIDsToday(try await fresh.current()))
    #expect(try await setup.current().week == original.week)
}

@Test func aDayModeEndsAtMidnight() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    await setup.coordinator.setMode(.skip)

    setup.clock.set(try Fixtures.november(8, hour: 8))
    await setup.coordinator.refresh()

    #expect(try await setup.current().mode == nil)
}

@Test func aDayModeStaysWhenComingBack() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    await setup.coordinator.setMode(.skip)
    let skipped = try await setup.current()

    setup.clock.set(try Fixtures.november(7, hour: 10))
    await setup.coordinator.refresh()
    let after = try await setup.current()

    #expect(after.mode == .skip)
    #expect(after.week == skipped.week)
}

@Test func replanningTodayMakesANewPlanFromNowWithNoMode() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    await setup.coordinator.setMode(.skip)
    #expect(taskIDsToday(try await setup.current()).isEmpty)

    await setup.coordinator.replanToday()
    let replanned = try await setup.current()

    #expect(replanned.mode == nil)
    #expect(taskIDsToday(replanned) == Set(setup.tasks.map(\.id)))
}

// MARK: Rests

/// Plants and Vacuum already done; a task of no effort due today, in the evening; a floor high enough to want a rest before it.
private func tiredSaturday() async throws -> (setup: Setup, taxReturn: TonyTask) {
    var configuration = try Fixtures.configuration()
    configuration.energy.minimumChargePercent = 95
    configuration.energy.minimumBedtimeChargePercent = 105
    let setup = try Setup(configuration: configuration)
    let doneAt = try Fixtures.november(7, hour: 7, minute: 30)
    for task in setup.tasks {
        await setup.repository.save(Completion(id: UUID(), taskID: task.id, stepID: task.steps[0].id, date: doneAt, outcome: .done))
        await setup.repository.save(Completion(id: UUID(), taskID: task.id, date: doneAt, outcome: .done))
    }
    let step = Step(id: try Fixtures.identifier(300), name: "Tax return", duration: 30 * 60, requirements: Requirements(windows: [.evening]))
    var taxReturn = try Fixtures.task(3, "Tax return", cadence: nil, steps: [step], mustHappenBy: try Fixtures.november(7))
    taxReturn.effort = Effort(physical: .none, mental: .none, feeling: .neutral)
    await setup.repository.save(taxReturn)
    return (setup, taxReturn)
}

@Test func addingTheRestPutsANapTaskInTodayAtTheRestsTime() async throws {
    let (setup, taxReturn) = try await tiredSaturday()
    await setup.coordinator.start()
    let before = try await setup.current()
    let rest = try #require(before.plan.rests.first)
    let taxItem = try #require(before.plan.items.first { $0.taskID == taxReturn.id })

    try await setup.coordinator.acceptRest(rest, named: "Nap")
    let after = try await setup.current()

    let nap = try #require(after.tasks.first { $0.kind == .rest })
    #expect(nap.name == "Nap")
    #expect(nap.steps.map(\.duration) == [rest.interval.duration])
    #expect(after.plan.items.first { $0.taskID == nap.id }?.interval == rest.interval)
    #expect(after.plan.items.first { $0.taskID == taxReturn.id }?.interval == taxItem.interval)
    #expect(after.plan.rests.isEmpty)
}

@Test func closingTheRestHidesItForTheRestOfTheDay() async throws {
    let (setup, taxReturn) = try await tiredSaturday()
    await setup.coordinator.start()
    let before = try await setup.current()
    let rest = try #require(before.plan.rests.first)

    await setup.coordinator.dismissRest(rest)
    setup.clock.set(try Fixtures.november(7, hour: 9))
    await setup.coordinator.refresh()
    let after = try await setup.current()

    #expect(after.plan.rests.isEmpty)
    #expect(after.plan.items.first { $0.taskID == taxReturn.id }?.interval == before.plan.items.first { $0.taskID == taxReturn.id }?.interval)
}

// MARK: Moving

/// Strip the bed, then make it an hour later: two steps of 15 minutes.
private func bedSheets() throws -> TonyTask {
    try Fixtures.task(7, "Bed sheets", rank: 2, steps: [
        Step(id: try Fixtures.identifier(701), name: "Strip the bed", duration: 15 * 60, minimumGapToNextStep: 60 * 60),
        Step(id: try Fixtures.identifier(702), name: "Make the bed", duration: 15 * 60),
    ])
}

private func item(of taskID: UUID, in setup: Setup) async throws -> DayPlan.Item {
    try #require(try await setup.current().plan.items.first { $0.taskID == taskID })
}

@Test func aMovedStepStartsWhereTheUserPutsIt() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    let plants = try await item(of: setup.tasks[0].id, in: setup)
    let vacuum = try await item(of: setup.tasks[1].id, in: setup)
    let three = try Fixtures.november(7, hour: 15)

    await setup.coordinator.move(vacuum, to: three)

    #expect(try await item(of: setup.tasks[1].id, in: setup).interval == DateInterval(start: three, duration: vacuum.interval.duration))
    #expect(try await item(of: setup.tasks[0].id, in: setup).interval == plants.interval)
}

@Test func theLaterStepsOfAMovedTaskShiftWithItKeepingTheirOrderAndGaps() async throws {
    let setup = try Setup()
    let sheets = try bedSheets()
    await setup.repository.save(sheets)
    await setup.coordinator.start()
    let before = try await setup.current().plan.items.filter { $0.taskID == sheets.id }
    #expect(before.count == 2)
    let two = try Fixtures.november(7, hour: 14)

    await setup.coordinator.move(before[0], to: two)
    let after = try await setup.current().plan.items.filter { $0.taskID == sheets.id }

    let shift = two.timeIntervalSince(before[0].interval.start)
    #expect(after.map(\.stepID) == before.map(\.stepID))
    #expect(after.map(\.interval) == before.map { DateInterval(start: $0.interval.start.addingTimeInterval(shift), duration: $0.interval.duration) })
}

@Test func aStepMovedIntoThePastStartsNow() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    let vacuum = try await item(of: setup.tasks[1].id, in: setup)
    setup.clock.set(try Fixtures.november(7, hour: 10))

    await setup.coordinator.move(vacuum, to: try Fixtures.november(7, hour: 7))

    #expect(try await item(of: setup.tasks[1].id, in: setup).interval.start == (try Fixtures.november(7, hour: 10)))
}

@Test func aStepMovedOntoAMeetingStartsWhenTheMeetingEnds() async throws {
    let setup = try Setup()
    let dentist = DateInterval(start: try Fixtures.november(7, hour: 15), end: try Fixtures.november(7, hour: 16))
    setup.calendarSource.replaceEvents([CalendarEvent(interval: dentist, title: "Dentist")])
    await setup.coordinator.start()
    let vacuum = try await item(of: setup.tasks[1].id, in: setup)

    await setup.coordinator.move(vacuum, to: try Fixtures.november(7, hour: 15, minute: 30))

    #expect(try await item(of: setup.tasks[1].id, in: setup).interval.start == dentist.end)
}

@Test(.tags(.toVerify)) func aStepMovedOntoAnotherActiveStepStartsWhenThatOneEnds() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    let plants = try await item(of: setup.tasks[0].id, in: setup)
    let vacuum = try await item(of: setup.tasks[1].id, in: setup)

    await setup.coordinator.move(vacuum, to: plants.interval.start.addingTimeInterval(10 * 60))

    #expect(try await item(of: setup.tasks[1].id, in: setup).interval.start == plants.interval.end)
}

@Test func aStepCanBeMovedOutsideItsWindows() async throws {
    let setup = try Setup()
    let meal = try mealPrep(windows: [.evening])
    await setup.repository.save(meal)
    await setup.coordinator.start()
    await setup.coordinator.addToToday(meal.id)
    let ten = try Fixtures.november(7, hour: 10)

    await setup.coordinator.move(try await item(of: meal.id, in: setup), to: ten)

    #expect(try await item(of: meal.id, in: setup).interval.start == ten)
}

@Test(.tags(.toVerify)) func moveEarlierTakesTheNearestFreeSlotThatEndsBeforeTheStep() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    await setup.coordinator.move(try await item(of: setup.tasks[1].id, in: setup), to: try Fixtures.november(7, hour: 15))

    await setup.coordinator.moveEarlier(try await item(of: setup.tasks[1].id, in: setup))

    #expect(try await item(of: setup.tasks[1].id, in: setup).interval.start == (try Fixtures.november(7, hour: 14, minute: 30)))
}

@Test(.tags(.toVerify)) func moveLaterTakesTheNearestFreeSlotThatStartsAfterTheStep() async throws {
    let setup = try Setup()
    let call = DateInterval(start: try Fixtures.november(7, hour: 15, minute: 30), end: try Fixtures.november(7, hour: 16, minute: 30))
    setup.calendarSource.replaceEvents([CalendarEvent(interval: call, title: "Call")])
    await setup.coordinator.start()
    await setup.coordinator.move(try await item(of: setup.tasks[1].id, in: setup), to: try Fixtures.november(7, hour: 15))

    await setup.coordinator.moveLater(try await item(of: setup.tasks[1].id, in: setup))

    #expect(try await item(of: setup.tasks[1].id, in: setup).interval.start == call.end)
}

@Test(.tags(.toVerify)) func moveEarlierWithNoFreeSlotBeforeLeavesTheStepWhereItIs() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    let first = try #require(try await setup.current().plan.items.first)
    #expect(first.interval.start == (try Fixtures.november(7, hour: 8)))

    await setup.coordinator.moveEarlier(first)

    #expect(try await setup.current().plan.items.first { $0.stepID == first.stepID }?.interval == first.interval)
}

// MARK: Health

private func asleep(_ start: Date, _ end: Date) -> SleepSample {
    SleepSample(interval: DateInterval(start: start, end: end), stage: .asleep)
}

/// Whether today's forecast is asleep at that hour of 7 November.
private func isAsleep(atHour hour: Int, in setup: Setup) async throws -> Bool {
    let forecast = try #require(try await setup.current().forecast)
    return forecast.asleep[hour * 60]
}

@Test func planningKeepsOneNightAndOneDayOfWorkoutsPerDayOfTheWarmUpFromHealth() async throws {
    let samples = HealthSamples(
        sleep: [
            asleep(try Fixtures.november(6, hour: 23), try Fixtures.november(7, hour: 7)),
            // Before the 7 warm-up days.
            asleep(try Fixtures.november(4, hour: 23) - 6 * 86_400, try Fixtures.november(5, hour: 7) - 6 * 86_400),
        ],
        workouts: [WorkoutSample(interval: DateInterval(start: try Fixtures.november(6, hour: 18), duration: 3600), averageMETs: 7)]
    )
    let setup = try Setup(health: FakeHealthSource(samples: samples))

    await setup.coordinator.start()

    let night = Night(
        day: try Fixtures.november(7),
        interval: DateInterval(start: try Fixtures.november(6, hour: 23), end: try Fixtures.november(7, hour: 7)),
        minutesAsleep: 480,
        awakenings: 0,
        source: .sleepTracker
    )
    #expect(await setup.repository.storedNights == [night])
    let workouts = await setup.repository.storedWorkoutDays
    let sixth = try Fixtures.november(6)
    let warmUpStart = try Fixtures.november(7) - 7 * 86_400
    #expect(workouts.first { $0.day == sixth }?.workouts == [
        Workout(interval: DateInterval(start: try Fixtures.november(6, hour: 18), duration: 3600), intensity: .vigorous)
    ])
    #expect(workouts.allSatisfy { $0.day >= warmUpStart })
}

@Test func lastNightFromHealthPlansTodaysMorning() async throws {
    let samples = HealthSamples(sleep: [asleep(try Fixtures.november(7, hour: 2), try Fixtures.november(7, hour: 6))])
    let setup = try Setup(health: FakeHealthSource(samples: samples))

    await setup.coordinator.start()

    #expect(try await isAsleep(atHour: 1, in: setup) == false)
    #expect(try await isAsleep(atHour: 3, in: setup))
}

@Test func withoutHealthDataTheRoutinesNightsPlanTheDay() async throws {
    let setup = try Setup()

    await setup.coordinator.start()

    #expect(try await isAsleep(atHour: 1, in: setup))
    #expect(await setup.repository.storedNights.isEmpty)
}

@Test func whenHealthCannotBeReadTheNightsKeptBeforePlanTheDay() async throws {
    let setup = try Setup(health: FakeHealthSource(fails: true))
    let kept = Night(
        day: try Fixtures.november(7),
        interval: DateInterval(start: try Fixtures.november(7, hour: 2), end: try Fixtures.november(7, hour: 6)),
        minutesAsleep: 240,
        awakenings: 0,
        source: .sleepTracker
    )
    await setup.repository.setNights([kept])

    await setup.coordinator.start()

    #expect(try await isAsleep(atHour: 1, in: setup) == false)
    #expect(try await isAsleep(atHour: 3, in: setup))
    #expect(await setup.repository.storedNights == [kept])
}

@Test func whenHealthIsUnavailableTheNightsAndWorkoutsKeptBeforeStay() async throws {
    let setup = try Setup(health: FakeHealthSource(isAvailable: false))
    let night = Night(
        day: try Fixtures.november(7),
        interval: DateInterval(start: try Fixtures.november(7, hour: 2), end: try Fixtures.november(7, hour: 6)),
        minutesAsleep: 240,
        awakenings: 0,
        source: .sleepTracker
    )
    let workouts = WorkoutDay(day: try Fixtures.november(6), workouts: [Workout(interval: DateInterval(start: try Fixtures.november(6, hour: 18), duration: 3600), intensity: .vigorous)])
    await setup.repository.setNights([night])
    await setup.repository.setWorkoutDays([workouts])

    await setup.coordinator.start()

    #expect(await setup.repository.storedNights == [night])
    #expect(await setup.repository.storedWorkoutDays == [workouts])
}

@Test func aReadWithoutSleepOrWorkoutsForADayReplacesTheNightAndWorkoutsKeptBefore() async throws {
    let setup = try Setup(health: FakeHealthSource())
    let night = Night(
        day: try Fixtures.november(7),
        interval: DateInterval(start: try Fixtures.november(7, hour: 2), end: try Fixtures.november(7, hour: 6)),
        minutesAsleep: 240,
        awakenings: 0,
        source: .sleepTracker
    )
    let workouts = WorkoutDay(day: try Fixtures.november(6), workouts: [Workout(interval: DateInterval(start: try Fixtures.november(6, hour: 18), duration: 3600), intensity: .vigorous)])
    await setup.repository.setNights([night])
    await setup.repository.setWorkoutDays([workouts])

    await setup.coordinator.start()

    #expect(await setup.repository.storedNights.isEmpty)
    #expect(await setup.repository.storedWorkoutDays.first { $0.day == workouts.day }?.workouts == [])
    #expect(try await isAsleep(atHour: 1, in: setup))
}

@Test func thePlanCheckHasALinePerNightWithItsSourceTimesAwakeningsAndHeartRate() async throws {
    let samples = HealthSamples(
        sleep: [
            asleep(try Fixtures.november(6, hour: 23, minute: 10), try Fixtures.november(7, hour: 2)),
            SleepSample(interval: DateInterval(start: try Fixtures.november(7, hour: 2), duration: 300), stage: .awake),
            asleep(try Fixtures.november(7, hour: 2, minute: 5), try Fixtures.november(7, hour: 6, minute: 50)),
        ],
        heartRates: [HeartRateSample(date: try Fixtures.november(7, hour: 3), beatsPerMinute: 54)]
    )
    let setup = try Setup(health: FakeHealthSource(samples: samples))
    await setup.coordinator.start()

    let lines = await setup.coordinator.planCheck()

    #expect(lines.contains("Night to Saturday 7: sleep tracker 23:10–6:50, 1 awakening, heart rate 54."))
    #expect(lines.contains("Night to Friday 6: routine 23:00–7:00."))
}

// MARK: Planning ahead

/// Sheets, every 5 days, done on Friday 6 November: due again on Wednesday 11, the fifth day of the week planned.
private func sheetsDoneYesterday(_ setup: Setup) async throws -> TonyTask {
    let sheets = try Fixtures.task(8, "Sheets", rank: 2)
    await setup.repository.save(sheets)
    await setup.repository.save(Completion(id: try Fixtures.identifier(800), taskID: sheets.id, date: try Fixtures.november(6, hour: 18), outcome: .done))
    return sheets
}

/// The day of the week planned from Saturday 7 November: 0 is today, 4 is Wednesday 11.
private let wednesday = 4

private func items(of taskID: UUID, onDay index: Int, in setup: Setup) async throws -> [DayPlan.Item] {
    try await setup.current().week.days[index].plan.items.filter { $0.taskID == taskID }
}

private func item(of taskID: UUID, onDay index: Int, in setup: Setup) async throws -> DayPlan.Item {
    try #require(try await items(of: taskID, onDay: index, in: setup).first)
}

@Test func aStepMovedOnALaterDayStartsWhereTheUserPutsIt() async throws {
    let setup = try Setup()
    let sheets = try await sheetsDoneYesterday(setup)
    await setup.coordinator.start()
    let six = try Fixtures.november(11, hour: 18)

    await setup.coordinator.move(try await item(of: sheets.id, onDay: wednesday, in: setup), to: six)

    #expect(try await item(of: sheets.id, onDay: wednesday, in: setup).interval.start == six)
}

@Test func aStepMovedOnALaterDayStaysThereWhenTheWeekIsPlannedAgain() async throws {
    let setup = try Setup()
    let sheets = try await sheetsDoneYesterday(setup)
    await setup.coordinator.start()
    let six = try Fixtures.november(11, hour: 18)
    await setup.coordinator.move(try await item(of: sheets.id, onDay: wednesday, in: setup), to: six)

    await setup.coordinator.refresh()
    await setup.coordinator.tasksChanged()
    await setup.coordinator.calendarChanged()

    #expect(try await item(of: sheets.id, onDay: wednesday, in: setup).interval.start == six)
}

@Test func aLaterDaysMovesAreKeptAfterARelaunch() async throws {
    let setup = try Setup()
    let sheets = try await sheetsDoneYesterday(setup)
    await setup.coordinator.start()
    let six = try Fixtures.november(11, hour: 18)
    await setup.coordinator.move(try await item(of: sheets.id, onDay: wednesday, in: setup), to: six)

    let relaunched = PlanCoordinator(
        repository: setup.repository,
        calendarSource: setup.calendarSource,
        weatherSource: setup.weatherSource,
        healthSource: setup.healthSource,
        calendar: Fixtures.calendar,
        configuration: try Fixtures.configuration()
    ) { setup.clock.now }
    await relaunched.start()

    let planned = try #require(await relaunched.current)
    #expect(planned.week.days[wednesday].plan.items.first { $0.taskID == sheets.id }?.interval.start == six)
}

@Test func aStepMovedOnALaterDayStaysThereWhenThatDayBecomesToday() async throws {
    let setup = try Setup()
    let sheets = try await sheetsDoneYesterday(setup)
    await setup.coordinator.start()
    let six = try Fixtures.november(11, hour: 18)
    await setup.coordinator.move(try await item(of: sheets.id, onDay: wednesday, in: setup), to: six)

    setup.clock.set(try Fixtures.november(11, hour: 8))
    await setup.coordinator.refresh()
    if try await !setup.current().unchecked.isEmpty {
        try await setup.coordinator.answerYesterday(done: [])
    }

    #expect(try await item(of: sheets.id, onDay: 0, in: setup).interval.start == six)
}

@Test func aTaskMovedToAnotherLaterDayStartsThereAndLeavesTheDayItWasOn() async throws {
    let setup = try Setup()
    let sheets = try await sheetsDoneYesterday(setup)
    await setup.coordinator.start()
    let friday = try Fixtures.november(13, hour: 18)

    await setup.coordinator.move(try await item(of: sheets.id, onDay: wednesday, in: setup), to: friday)
    await setup.coordinator.refresh()

    #expect(try await items(of: sheets.id, onDay: wednesday, in: setup).isEmpty)
    #expect(try await items(of: sheets.id, onDay: wednesday + 1, in: setup).isEmpty)
    #expect(try await item(of: sheets.id, onDay: wednesday + 2, in: setup).interval.start == friday)
}

@Test func aTodayTaskMovedToALaterDayLeavesTodayAndStartsThere() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    let vacuum = setup.tasks[1]
    let monday = try Fixtures.november(9, hour: 18)

    await setup.coordinator.move(try await item(of: vacuum.id, onDay: 0, in: setup), to: monday)
    await setup.coordinator.refresh()

    #expect(try await items(of: vacuum.id, onDay: 0, in: setup).isEmpty)
    #expect(try await item(of: vacuum.id, onDay: 2, in: setup).interval.start == monday)
}

@Test func aLaterDayTaskMovedToTodayStartsThereAndLeavesItsDay() async throws {
    let setup = try Setup()
    let sheets = try await sheetsDoneYesterday(setup)
    await setup.coordinator.start()
    let three = try Fixtures.november(7, hour: 15)

    await setup.coordinator.move(try await item(of: sheets.id, onDay: wednesday, in: setup), to: three)
    await setup.coordinator.refresh()

    #expect(try await item(of: sheets.id, onDay: 0, in: setup).interval.start == three)
    #expect(try await items(of: sheets.id, onDay: wednesday, in: setup).isEmpty)
}

@Test func aStepMovedOnALaterDayOntoAMeetingStartsWhenTheMeetingEnds() async throws {
    let setup = try Setup()
    let dentist = DateInterval(start: try Fixtures.november(11, hour: 18), end: try Fixtures.november(11, hour: 19))
    setup.calendarSource.replaceEvents([CalendarEvent(interval: dentist, title: "Dentist")])
    let sheets = try await sheetsDoneYesterday(setup)
    await setup.coordinator.start()

    await setup.coordinator.move(try await item(of: sheets.id, onDay: wednesday, in: setup), to: try Fixtures.november(11, hour: 18, minute: 30))

    #expect(try await item(of: sheets.id, onDay: wednesday, in: setup).interval.start == dentist.end)
}

@Test func aMeetingAddedOnAStepMovedOnALaterDayPlacesItAgainThatDay() async throws {
    let setup = try Setup()
    let sheets = try await sheetsDoneYesterday(setup)
    await setup.coordinator.start()
    await setup.coordinator.move(try await item(of: sheets.id, onDay: wednesday, in: setup), to: try Fixtures.november(11, hour: 18))

    let dentist = DateInterval(start: try Fixtures.november(11, hour: 18), end: try Fixtures.november(11, hour: 19))
    setup.calendarSource.replaceEvents([CalendarEvent(interval: dentist, title: "Dentist")])
    await setup.coordinator.calendarChanged()

    let moved = try await item(of: sheets.id, onDay: wednesday, in: setup)
    #expect(!moved.interval.overlaps(dentist))
}

@Test func theLaterStepsOfATaskMovedOnALaterDayShiftWithItKeepingTheirOrderAndGaps() async throws {
    let setup = try Setup()
    let sheets = try bedSheets()
    await setup.repository.save(sheets)
    await setup.repository.save(Completion(id: try Fixtures.identifier(800), taskID: sheets.id, date: try Fixtures.november(6, hour: 18), outcome: .done))
    await setup.coordinator.start()
    let before = try await items(of: sheets.id, onDay: wednesday, in: setup)
    #expect(before.count == 2)
    let six = try Fixtures.november(11, hour: 18)

    await setup.coordinator.move(before[0], to: six)
    let after = try await items(of: sheets.id, onDay: wednesday, in: setup)

    let shift = six.timeIntervalSince(before[0].interval.start)
    #expect(after.map(\.stepID) == before.map(\.stepID))
    #expect(after.map(\.interval) == before.map { DateInterval(start: $0.interval.start.addingTimeInterval(shift), duration: $0.interval.duration) })
}

@Test(.tags(.toVerify)) func moveEarlierOnALaterDayTakesTheNearestFreeSlotThatEndsBeforeTheStep() async throws {
    let setup = try Setup()
    let sheets = try await sheetsDoneYesterday(setup)
    await setup.coordinator.start()
    await setup.coordinator.move(try await item(of: sheets.id, onDay: wednesday, in: setup), to: try Fixtures.november(11, hour: 18))

    await setup.coordinator.moveEarlier(try await item(of: sheets.id, onDay: wednesday, in: setup))

    #expect(try await item(of: sheets.id, onDay: wednesday, in: setup).interval.start == (try Fixtures.november(11, hour: 17, minute: 30)))
}

@Test(.tags(.toVerify)) func moveLaterOnALaterDayTakesTheNearestFreeSlotThatStartsAfterTheStep() async throws {
    let setup = try Setup()
    let call = DateInterval(start: try Fixtures.november(11, hour: 18, minute: 30), end: try Fixtures.november(11, hour: 19, minute: 30))
    setup.calendarSource.replaceEvents([CalendarEvent(interval: call, title: "Call")])
    let sheets = try await sheetsDoneYesterday(setup)
    await setup.coordinator.start()
    await setup.coordinator.move(try await item(of: sheets.id, onDay: wednesday, in: setup), to: try Fixtures.november(11, hour: 18))

    await setup.coordinator.moveLater(try await item(of: sheets.id, onDay: wednesday, in: setup))

    #expect(try await item(of: sheets.id, onDay: wednesday, in: setup).interval.start == call.end)
}

@Test func notThatDayMovesTheTaskToItsNextGoodDay() async throws {
    let setup = try Setup()
    let sheets = try await sheetsDoneYesterday(setup)
    await setup.coordinator.start()

    await setup.coordinator.notThatDay(try await item(of: sheets.id, onDay: wednesday, in: setup))

    #expect(try await items(of: sheets.id, onDay: wednesday, in: setup).isEmpty)
    #expect(try await !items(of: sheets.id, onDay: wednesday + 1, in: setup).isEmpty)
}

@Test func notThatDayHoldsWhenTheWeekIsPlannedAgain() async throws {
    let setup = try Setup()
    let sheets = try await sheetsDoneYesterday(setup)
    await setup.coordinator.start()
    await setup.coordinator.notThatDay(try await item(of: sheets.id, onDay: wednesday, in: setup))

    await setup.coordinator.refresh()
    await setup.coordinator.tasksChanged()

    #expect(try await items(of: sheets.id, onDay: wednesday, in: setup).isEmpty)
}

@Test func notThatDayLeavesATaskWithADeadlineWhereItIs() async throws {
    let setup = try Setup()
    let passport = try Fixtures.task(10, "Passport", rank: 2, cadence: nil, mustHappenBy: try Fixtures.november(12))
    await setup.repository.save(passport)
    await setup.coordinator.start()
    let monday = try Fixtures.november(9, hour: 18)
    await setup.coordinator.move(try await item(of: passport.id, onDay: 0, in: setup), to: monday)

    await setup.coordinator.notThatDay(try await item(of: passport.id, onDay: 2, in: setup))

    #expect(try await item(of: passport.id, onDay: 2, in: setup).interval.start == monday)
}

@Test(.tags(.toVerify)) func aTaskDoneTodayLeavesTheLaterDayItWasMovedTo() async throws {
    let setup = try Setup()
    let sheets = try await sheetsDoneYesterday(setup)
    await setup.coordinator.start()
    await setup.coordinator.move(try await item(of: sheets.id, onDay: wednesday, in: setup), to: try Fixtures.november(11, hour: 18))

    try await setup.coordinator.markDone(sheets.id)

    #expect(try await items(of: sheets.id, onDay: wednesday, in: setup).isEmpty)
}

@Test func finishingOneStepOfATaskMovedOnALaterDayKeepsItsOtherStepsThere() async throws {
    let setup = try Setup()
    let sheets = try bedSheets()
    await setup.repository.save(sheets)
    await setup.repository.save(Completion(id: try Fixtures.identifier(800), taskID: sheets.id, date: try Fixtures.november(6, hour: 18), outcome: .done))
    await setup.coordinator.start()
    let before = try await items(of: sheets.id, onDay: wednesday, in: setup)
    let six = try Fixtures.november(11, hour: 18)
    await setup.coordinator.move(before[0], to: six)
    let moved = try await items(of: sheets.id, onDay: wednesday, in: setup)

    try await setup.coordinator.record(.done, on: moved[0])

    let after = try await items(of: sheets.id, onDay: wednesday, in: setup)
    #expect(after.map(\.stepID).contains(moved[1].stepID))
    #expect(after.first { $0.stepID == moved[1].stepID }?.interval == moved[1].interval)
}

@Test func aTaskMovedToAnEarlierLaterDayStartsThereAndLeavesTheDayItWasOn() async throws {
    let setup = try Setup()
    let sheets = try await sheetsDoneYesterday(setup)
    await setup.coordinator.start()
    let monday = try Fixtures.november(9, hour: 7)

    await setup.coordinator.move(try await item(of: sheets.id, onDay: wednesday, in: setup), to: monday)

    #expect(try await item(of: sheets.id, onDay: 2, in: setup).interval.start == monday)
    #expect(try await items(of: sheets.id, onDay: wednesday, in: setup).isEmpty)
}
