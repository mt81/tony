import Foundation
import Testing
@testable import TonyCore

// Days are days of November 2026; a setup starts on Saturday 7 at 8:00, and the coordinator first reads 7 days.

private func busyDays(from first: Int, to last: Int) throws -> [CalendarEvent] {
    try (first...last).map { CalendarEvent(interval: try Fixtures.busyDay($0)) }
}

@Test func aNewSetThatFitsNoDayReadButFitsALaterWeekIsPlacedOnTheFirstDayThatFits() async throws {
    // Sheet row 12
    let task = try Fixtures.task(1, "Plants", cadence: .every(1, .day))
    // Days 0 to 11 are taken, Thursday 19 is day 12: the second week is read.
    let setup = try Setup(tasks: [task], events: try busyDays(from: 7, to: 18))

    await setup.coordinator.start()

    #expect(try #require(await setup.kept().first).day == (try Fixtures.november(19)))
    #expect(try await setup.current().contexts.count == 14)
}

@Test func aSetThatFitsNoDayReadMakesTheCoordinatorReadOneMoreWeekUntilAnEmptyWeekStillDoesNotFit() async throws {
    // Sheet row 201
    let task = try Fixtures.task(1, "Plants", cadence: .every(1, .day), requirements: Requirements(location: .office))
    var routine = Fixtures.routine()
    routine.homeDays = []
    routine.officeDays = []
    // A meeting in the first week: the second week is empty, and the set still fits none of it.
    let setup = try Setup(routine: routine, tasks: [task], events: [CalendarEvent(interval: try Fixtures.busyDay(8))])

    await setup.coordinator.start()

    #expect(try await setup.current().contexts.count == 14)
    #expect(try #require(await setup.kept().first).day == (try Fixtures.november(7)))
}

@Test func theSchedulerAsksForMoreDaysOnlyWhileTheLastWeekReadIsNotEmpty() throws {
    // Sheet row 201
    var scene = try SchedulerScene([try Fixtures.task(1, "Plants", cadence: .every(1, .day))])
    scene.dayCount = 7
    scene.busyIntervals = try (7...13).map { try Fixtures.busyDay($0) }
    #expect(try scene.output().needsMoreDaysFor == ["Plants"])

    scene.busyIntervals = []
    scene.tasks[0].requirements = Requirements(location: .office)
    scene.takeWeekOff()
    #expect(try scene.output().needsMoreDays == false)
}

@Test func pushingTasksOffTheLastDayReadReadsOneMoreWeek() async throws {
    // Sheet row 204
    let victim = try Fixtures.task(2, "Victim", steps: [Subtask(id: try Fixtures.identifier(200), name: "Victim", duration: 24 * 3600)])
    let plants = try Fixtures.task(1, "Plants", cadence: nil, requirements: Requirements(location: .office), mustHappenBy: try Fixtures.november(13, hour: 20))
    var routine = Fixtures.routine()
    routine.homeDays = []
    routine.officeDays = []
    let list = [try #require(victim.schedulerSet(setID: UUID(), scheduledAt: try Fixtures.november(13)))]
    let setup = try Setup(routine: routine, tasks: [plants, victim], list: list)

    await setup.coordinator.start()

    let kept = await setup.kept()
    #expect(try await setup.current().contexts.count == 14)
    #expect(try #require(kept.first { $0.taskID == plants.id }).day == (try Fixtures.november(13)))
    #expect(try #require(kept.first { $0.taskID == victim.id }).day == (try Fixtures.november(14)))
}

@Test func aTaskPlacedBeyondTheFirstSevenDaysIsPlacedAgainWhenAMeetingIsAddedOverIt() async throws {
    // Sheet row 205
    let chore = try Fixtures.task(1, "Chore")
    let placed = try #require(chore.schedulerSet(setID: UUID(), scheduledAt: try Fixtures.november(20, hour: 10)))
    let meeting = DateInterval(start: try Fixtures.november(20, hour: 9, minute: 30), end: try Fixtures.november(20, hour: 11))
    let setup = try Setup(tasks: [chore], list: [placed], events: [CalendarEvent(interval: meeting)])

    await setup.coordinator.start()

    let moved = try #require(await setup.kept().first)
    #expect(moved.scheduledAt != placed.scheduledAt)
    #expect(!moved.interval.overlaps(meeting))
}
