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
    func routine() -> Routine? { storedRoutine }
    func save(_ routine: Routine) { storedRoutine = routine }
    func preferences() -> [Preference] { [] }
    func save(_ preference: Preference) {}

    private(set) var storedPlan: SavedPlan?

    func savedPlan() -> SavedPlan? { storedPlan }
    func save(_ plan: SavedPlan) { storedPlan = plan }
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
    let coordinator: PlanCoordinator
    let tasks: [TonyTask]

    /// `plantsNeed` is the only weather the first task can be done in.
    init(
        routine: Routine? = nil,
        access: PermissionStatus = .granted,
        forecast: WeatherCondition? = nil,
        plantsNeed: Set<WeatherCondition> = [],
        day: Int = 7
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
        coordinator = PlanCoordinator(
            repository: repository,
            calendarSource: calendarSource,
            weatherSource: weatherSource,
            calendar: Fixtures.calendar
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
    #expect(await setup.repository.storedPlan?.week.days.first?.plan == morning)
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
    #expect(waiting.plan.items.isEmpty)
    #expect(planned.unchecked.isEmpty)
    // Plants counts as done yesterday, so it is not due again; the vacuum is.
    #expect(planned.plan.items.map(\.taskID) == [setup.tasks[1].id])
    #expect(planned.completions.contains { $0.taskID == setup.tasks[0].id && $0.stepID == nil && Fixtures.calendar.isDate($0.date, inSameDayAs: yesterday) })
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

@Test func doneLeavesTheLaterDaysAsTheyAre() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    let before = try await setup.current().week
    let first = try #require(before.days[0].plan.items.first)

    try await setup.coordinator.record(.done, on: first)

    #expect(try await setup.current().week.days.dropFirst() == before.days.dropFirst())
}

@Test(.tags(.toVerify)) func aClashingTaskThatNoLongerFitsTodayIsDroppedAndTheLaterDaysStay() async throws {
    let setup = try Setup()
    await setup.coordinator.start()
    let before = try await setup.current().week

    let allDay = DateInterval(start: try Fixtures.november(7, hour: 8), end: try Fixtures.november(7, hour: 23))
    setup.calendarSource.replaceEvents([CalendarEvent(interval: allDay, title: "Wedding")])
    await setup.coordinator.calendarChanged()
    let after = try await setup.current().week

    #expect(!before.days[0].plan.items.isEmpty)
    #expect(after.days[0].plan.items.isEmpty)
    #expect(after.days.dropFirst() == before.days.dropFirst())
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
    let step = Step(id: try Fixtures.identifier(900), name: "Meal prep", mode: .active, duration: hours * 3600, requirements: Requirements(windows: windows))
    var task = try Fixtures.task(9, "Meal prep", rank: 2, cadence: .weekdays([.sunday]), steps: [step])
    task.createdAt = try Fixtures.november(8)
    task.effort = effort
    return task
}

private func plannedToday(_ taskID: UUID, in planned: PlannedDay) -> [DayPlan.Item] {
    planned.week.days[0].plan.items.filter { $0.taskID == taskID }
}

@Test func anAddedTaskLeavesItsLaterDayAndTakesTodaysFirstFreeSlot() async throws {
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
    #expect(!after.week.days.dropFirst().contains { $0.plan.items.contains { $0.taskID == task.id } })
    #expect(added.interval.start == others.map(\.interval.end).max())
    #expect(others == before.plan.items)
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
