import Foundation
import Synchronization
import Testing
@testable import TonyCore

// Days are days of November 2026; a setup starts on Saturday 7 at 8:00 with Plants and Vacuum due.

// MARK: Publishing the days

@Test func startingPublishesTheDaysOfTheScheduler() async throws {
    // Sheet row 115
    let setup = try Setup()
    var plans = await setup.coordinator.plans().makeAsyncIterator()

    await setup.coordinator.start()

    let planned = try #require(await plans.next())
    #expect(planned.plan.items.map(\.taskID) == setup.tasks.map(\.id))
    #expect(planned.plannedAt == (try Fixtures.november(7, hour: 8)))
    #expect(planned == (try await setup.current()))
}

@Test func aScreenThatSubscribesAfterTheDaysAreMadeGetsTheLatestAtOnce() async throws {
    // Sheet row 116
    let setup = try Setup()
    await setup.coordinator.start()

    var plans = await setup.coordinator.plans().makeAsyncIterator()

    #expect(await plans.next() == (try await setup.current()))
}

@Test func theStandardRoutineIsUsedUntilOneIsSaved() async throws {
    // Sheet row 117
    let withoutRoutine = try Setup(day: 3)
    await withoutRoutine.coordinator.start()
    #expect(try await withoutRoutine.current().context.blocks.allSatisfy { $0.location == .home })

    let withRoutine = try Setup(routine: Fixtures.routine(), day: 3)
    await withRoutine.coordinator.start()
    #expect(try await withRoutine.current().context.blocks.allSatisfy { $0.location == .office })
}

// MARK: The calendar

@Test func aCalendarChangePublishesNewDaysAndMovesATaskOnlyWhenAnEventNowOverlapsIt() async throws {
    // Sheet row 121
    let setup = try Setup()
    await setup.coordinator.start()
    let before = try await setup.undone(of: setup.tasks[0].id)
    var plans = await setup.coordinator.plans().makeAsyncIterator()
    _ = await plans.next()

    let evening = DateInterval(start: try Fixtures.november(7, hour: 20), duration: 3600)
    setup.calendarSource.replaceEvents([CalendarEvent(interval: evening)])
    let elsewhere = try #require(await plans.next())
    #expect(elsewhere.events.map(\.interval) == [evening])
    #expect(try await setup.undone(of: setup.tasks[0].id) == before)

    let overlapping = DateInterval(start: before[0].scheduledAt, duration: 3600)
    setup.calendarSource.replaceEvents([CalendarEvent(interval: overlapping)])
    let moved = try #require(await plans.next())
    #expect(moved.events.map(\.interval) == [overlapping])
    #expect(try await setup.undone(of: setup.tasks[0].id).allSatisfy { !$0.interval.overlaps(overlapping) })
}

@Test func theMeetingsOfTheDaysShownComeWithTheirCalendarColour() async throws {
    // Sheet row 131
    let setup = try Setup()
    let blue = CalendarEvent.Colour(red: 0.1, green: 0.7, blue: 0.97)
    let today = CalendarEvent(interval: DateInterval(start: try Fixtures.november(7, hour: 10), duration: 1800), title: "Daily scrum", calendarColour: blue)
    let thursday = CalendarEvent(interval: DateInterval(start: try Fixtures.november(12, hour: 10), duration: 1800), title: "Weekly sync")
    let afterTheDaysShown = CalendarEvent(interval: DateInterval(start: try Fixtures.november(14, hour: 10), duration: 1800), title: "Too far")
    setup.calendarSource.replaceEvents([today, thursday, afterTheDaysShown])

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

extension SchedulerCoordinator {
    /// Counts the request, then makes it, in one turn of the coordinator: once counted, the request has arrived.
    fileprivate func refresh(counting arrivals: Arrivals) async {
        arrivals.arrive()
        await refresh()
    }
}

@Test func manyCalendarEventsInARowDoNotMakeTheDaysOncePerEvent() async throws {
    // Sheet row 132
    let setup = try Setup()
    await setup.coordinator.start()
    let readsBefore = await setup.repository.taskReads
    let arrivals = Arrivals(expected: 25)
    await setup.repository.holdNextRead()

    await withTaskGroup(of: Void.self) { group in
        for _ in 0..<25 {
            group.addTask { await setup.coordinator.refresh(counting: arrivals) }
        }
        // The first run waits until every request has arrived, so they all arrive while it is being made.
        for await _ in arrivals.all {}
        await setup.repository.releaseRead()
    }

    let passes = await setup.repository.taskReads - readsBefore
    #expect((1...2).contains(passes))
}

@Test func withoutCalendarAccessTheDaysAreMadeWithNoBusyTime() async throws {
    // Sheet row 133
    let setup = try Setup(access: .denied)
    setup.calendarSource.replaceEvents([CalendarEvent(interval: DateInterval(start: try Fixtures.november(7, hour: 8), duration: 3600))])

    await setup.coordinator.start()

    #expect(try await setup.current().context.blocks.allSatisfy { $0.availability != .busy })
    #expect(try await setup.current().plan.items.count == 2)
}

@Test func whenTheStoreCannotBeReadThePreviousDaysStay() async throws {
    // Sheet row 134
    let setup = try Setup()
    await setup.coordinator.start()
    let before = try await setup.current()

    await setup.repository.setFails(true)
    setup.clock.set(try Fixtures.november(7, hour: 14))
    await setup.coordinator.refresh()

    #expect(try await setup.current() == before)
}

@Test func theWeatherIsNotReadWhenNoTaskNeedsIt() async throws {
    // Sheet row 136
    let setup = try Setup(routine: Fixtures.routineWithPlace, forecast: .rain)

    await setup.coordinator.start()

    #expect(setup.weatherSource.reads == 0)
    #expect(try await setup.current().context.conditions.weather == nil)
}

// MARK: Tasks added

/// Due only on Sundays, from Sunday 8 November (created the day before, every day): placed on that day, not today.
private func mealPrep(windows: Set<Window> = [], effort: Effort = Effort(), hours: Double = 0.5) throws -> TonyTask {
    let step = Subtask(id: try Fixtures.identifier(900), name: "Meal prep", duration: hours * 3600, requirements: Requirements(windows: windows))
    var task = try Fixtures.task(9, "Meal prep", rank: 2, cadence: .every(1, .day), requirements: Requirements(weekdays: [.sunday]), steps: [step])
    task.createdAt = try Fixtures.november(7)
    task.effort = effort
    return task
}

@Test func aNewTaskIsPlacedOnTheFirstDayThatFitsTodayIncluded() async throws {
    // Sheet row 138
    let setup = try Setup()
    await setup.coordinator.start()
    let passport = try Fixtures.task(3, "Passport", rank: 2, cadence: nil)

    await setup.repository.save(passport)
    await setup.coordinator.tasksChanged()

    #expect(try await setup.undone(of: passport.id).map(\.day) == [try Fixtures.november(7)])
}

@Test func aTaskAddedToTodayTakesTheFirstFreeSlotAndLeavesItsUsualDay() async throws {
    // Sheet row 142
    let task = try mealPrep()
    let setup = try Setup(tasks: [try Fixtures.task(1, "Plants"), task])
    await setup.coordinator.start()
    #expect(try await setup.undone(of: task.id).map(\.day) == [try Fixtures.november(8)])
    let others = try await setup.current().scheduled.filter { $0.taskID != task.id }

    await setup.coordinator.addToToday(task.id)

    let added = try await setup.undone(of: task.id)
    #expect(added.map(\.day) == [try Fixtures.november(7)])
    #expect(added[0].scheduledAt == others.map(\.interval.end).max())
}

@Test func aSubtaskMovedByHandToADayTheTaskDoesNotAllowStaysThere() async throws {
    // Sheet row 143
    let task = try mealPrep()
    let setup = try Setup(tasks: [try Fixtures.task(1, "Plants"), task])
    await setup.coordinator.start()
    let sunday = try #require(try await setup.undone(of: task.id).first)
    let tuesday = try Fixtures.november(10, hour: 18)

    await setup.coordinator.move(sunday.planItem, to: tuesday)
    await setup.coordinator.refresh()

    #expect(try await setup.undone(of: task.id).map(\.scheduledAt) == [tuesday])
}

@Test func aTaskAddedToTodayWithNoSlotInItsWindowsTakesTheFirstFreeSlot() async throws {
    // Sheet row 145
    let task = try mealPrep(windows: [.evening])
    let evening = DateInterval(start: try Fixtures.november(7, hour: 17), end: try Fixtures.november(7, hour: 23))
    let setup = try Setup(tasks: [try Fixtures.task(1, "Plants"), task], events: [CalendarEvent(interval: evening)])
    await setup.coordinator.start()
    let others = try await setup.current().scheduled.filter { $0.taskID != task.id }

    await setup.coordinator.addToToday(task.id)

    #expect(try await setup.undone(of: task.id).map(\.scheduledAt) == [try #require(others.map(\.interval.end).max())])
}

@Test func aTaskAddedToTodayOverTheBudgetIsPlacedAndCountsInTheForecast() async throws {
    // Sheet row 146
    let task = try mealPrep(effort: Effort(physical: .hard, mental: .demanding, feeling: .stressful), hours: 6)
    let setup = try Setup(tasks: [try Fixtures.task(1, "Plants"), task])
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

@Test func aTaskCheckedDoneRightAfterBeingAddedIsDoneNowAndStaysOnTodayAsDone() async throws {
    // Sheet row 147
    let task = try mealPrep()
    let setup = try Setup(tasks: [try Fixtures.task(1, "Plants"), task])
    await setup.coordinator.start()
    await setup.coordinator.addToToday(task.id)
    let now = try Fixtures.november(7, hour: 8, minute: 5)
    setup.clock.set(now)

    try await setup.coordinator.markDone(task.id)

    let item = try #require(try await setup.current().plan.items.first { $0.taskID == task.id })
    #expect(item.completedAt == now)
    #expect(await setup.repository.taskLog().filter { $0.taskID == task.id }.map(\.completedAt) == [now])
}

@Test func aTaskCheckedDoneFromTheTasksListIsDoneNowEvenBeforeAnyDaysAreMade() async throws {
    // Sheet row 148
    let laundry = try Fixtures.dueLaundry()
    let setup = try Setup(routine: Fixtures.routine(), day: 2, tasks: [laundry])

    try await setup.coordinator.markDone(laundry.id)

    let now = try Fixtures.november(2, hour: 8)
    let log = await setup.repository.taskLog()
    let next = await setup.kept().set(of: laundry.id)
    #expect(log.map(\.subtaskID) == laundry.steps.map(\.id))
    #expect(log.allSatisfy { $0.completedAt == now })
    #expect(next.count == 3)
    #expect(Set(next.map(\.setID)).isDisjoint(with: log.map(\.setID)))
}

// MARK: What an answer changes

enum Answer: CaseIterable, CustomTestStringConvertible {
    case later
    case notToday
    case move

    var testDescription: String { "\(self)" }
}

@Test(arguments: Answer.allCases)
func anAnswerChangesOnlyTheScheduledTimeAndMarksTheTaskPlacedByTheUser(answer: Answer) async throws {
    // Sheet row 28
    let setup = try Setup()
    await setup.coordinator.start()
    let planned = try #require(try await setup.undone(of: setup.tasks[0].id).first)

    switch answer {
    case .later: try await setup.coordinator.record(.later, on: planned.planItem)
    case .notToday: try await setup.coordinator.record(.notToday, on: planned.planItem)
    case .move: await setup.coordinator.move(planned.planItem, to: try Fixtures.november(7, hour: 15))
    }

    let after = try #require(try await setup.undone(of: setup.tasks[0].id).first)
    #expect(after.scheduledAt != planned.scheduledAt)
    #expect(after.placement == .user)
    #expect(after.with(scheduledAt: planned.scheduledAt, placement: .scheduler) == planned)
}

@Test func notTodayOnATaskPutsItAtTomorrowsEarliestTimeAndTomorrowsTasksMoveLater() async throws {
    // Sheet row 129
    var tomorrows = try Fixtures.task(2, "Tomorrow", rank: 1, cadence: .every(1, .day))
    tomorrows.createdAt = try Fixtures.november(7)
    let setup = try Setup(tasks: [try Fixtures.task(1, "Plants"), tomorrows])
    await setup.coordinator.start()
    let plants = try #require(try await setup.undone(of: setup.tasks[0].id).first)
    let tomorrowBefore = try #require(try await setup.undone(of: tomorrows.id).first)

    try await setup.coordinator.record(.notToday, on: plants.planItem)

    let moved = try #require(try await setup.undone(of: setup.tasks[0].id).first)
    let tomorrowAfter = try #require(try await setup.undone(of: tomorrows.id).first)
    #expect(moved.scheduledAt == tomorrowBefore.scheduledAt)
    #expect(tomorrowAfter.scheduledAt >= moved.interval.end)
}
