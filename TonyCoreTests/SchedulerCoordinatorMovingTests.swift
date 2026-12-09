import Foundation
import Testing
@testable import TonyCore

// Days are days of November 2026; a setup starts on Saturday 7 at 8:00, and Sheets, every 5 days, is due on Wednesday 11.

/// Strip the bed, then make it an hour later: two subtasks of 15 minutes.
private func bedSheets() throws -> TonyTask {
    try Fixtures.task(7, "Bed sheets", rank: 2, steps: [
        Subtask(id: try Fixtures.identifier(701), name: "Strip the bed", duration: 15 * 60, minimumGapToNextStep: 60 * 60),
        Subtask(id: try Fixtures.identifier(702), name: "Make the bed", duration: 15 * 60)
    ])
}

/// A task of every 5 days, done on Friday 6 November, so due again on Wednesday 11.
private func sheets() throws -> TonyTask {
    try Fixtures.task(8, "Sheets", rank: 2)
}

private func doneYesterday(_ task: TonyTask) throws -> [SchedulerTask] {
    [Fixtures.done(taskID: task.id, at: try Fixtures.november(6, hour: 18))]
}

/// Plants, Vacuum and Sheets, with Sheets done yesterday.
private func setupWithSheets() async throws -> (setup: Setup, sheets: TonyTask) {
    let sheets = try sheets()
    let setup = try Setup(tasks: [try Fixtures.task(1, "Plants"), try Fixtures.task(2, "Vacuum", rank: 1), sheets])
    await setup.repository.setLog(try doneYesterday(sheets))
    await setup.coordinator.start()
    return (setup, sheets)
}

// MARK: Moving

@Test func aSubtaskMovedByHandStartsWhereTheUserPutsIt() async throws {
    // Sheet row 159
    let sheets = try bedSheets()
    let setup = try Setup(tasks: [sheets])
    await setup.coordinator.start()
    let strip = try #require(try await setup.undone(of: sheets.id).first)
    let ten = try Fixtures.november(7, hour: 10)

    await setup.coordinator.move(strip.planItem, to: ten)

    #expect(try await setup.undone(of: sheets.id).first?.scheduledAt == ten)
}

// MARK: Later days

@Test func aSubtaskMovedOnALaterDayStartsWhereTheUserPutsIt() async throws {
    // Sheet row 174
    let (setup, sheets) = try await setupWithSheets()
    let wednesday = try #require(try await setup.undone(of: sheets.id).first)
    #expect(wednesday.day == (try Fixtures.november(11)))
    let six = try Fixtures.november(11, hour: 18)

    await setup.coordinator.move(wednesday.planItem, to: six)

    #expect(try await setup.undone(of: sheets.id).map(\.scheduledAt) == [six])
}

@Test func aSubtaskMovedOnALaterDayStaysThereWhenTheSchedulerRunsAgainTheAppRelaunchesAndTheDayBecomesToday() async throws {
    // Sheet row 175
    let (setup, sheets) = try await setupWithSheets()
    let six = try Fixtures.november(11, hour: 18)
    await setup.coordinator.move(try #require(try await setup.undone(of: sheets.id).first).planItem, to: six)

    await setup.coordinator.refresh()
    await setup.coordinator.tasksChanged()
    await setup.coordinator.calendarChanged()
    #expect(try await setup.undone(of: sheets.id).map(\.scheduledAt) == [six])

    let relaunched = SchedulerCoordinator(
        repository: setup.repository,
        calendarSource: setup.calendarSource,
        weatherSource: setup.weatherSource,
        healthSource: setup.healthSource,
        calendar: Fixtures.calendar,
        configuration: try Fixtures.configuration()
    ) { setup.clock.now }
    await relaunched.start()
    #expect(try #require(await relaunched.current).scheduled.filter { $0.taskID == sheets.id }.map(\.scheduledAt) == [six])

    setup.clock.set(try Fixtures.november(11, hour: 8))
    await setup.coordinator.refresh()
    #expect(try await setup.undone(of: sheets.id).map(\.scheduledAt) == [six])
}

@Test func aSubtaskSentAwayByNotThatDayDoesNotComeBackWhenTheSchedulerRunsAgain() async throws {
    // Sheet row 175
    let (setup, sheets) = try await setupWithSheets()
    let wednesday = try #require(try await setup.undone(of: sheets.id).first)

    await setup.coordinator.notThatDay(wednesday.planItem)
    await setup.coordinator.refresh()
    await setup.coordinator.tasksChanged()

    #expect(try await setup.undone(of: sheets.id).map(\.day) == [try Fixtures.november(12)])
}

struct MoveToAnotherDay: Sendable, CustomTestStringConvertible {
    var testDescription: String
    /// Whether Sheets moves, on Wednesday 11; otherwise Vacuum, today.
    var movesSheets: Bool
    var to: (day: Int, hour: Int)
}

private let movesToAnotherDay = [
    MoveToAnotherDay(testDescription: "a later day to another later day", movesSheets: true, to: (13, 18)),
    MoveToAnotherDay(testDescription: "today to a later day", movesSheets: false, to: (9, 18)),
    MoveToAnotherDay(testDescription: "a later day to today", movesSheets: true, to: (7, 15)),
    MoveToAnotherDay(testDescription: "a later day to an earlier later day", movesSheets: true, to: (9, 7))
]

@Test(arguments: movesToAnotherDay)
func aTaskMovedToAnotherDayStartsThereAndLeavesTheDayItWasOn(move: MoveToAnotherDay) async throws {
    // Sheet row 178
    let (setup, sheets) = try await setupWithSheets()
    let taskID = move.movesSheets ? sheets.id : setup.tasks[1].id
    let item = try #require(try await setup.undone(of: taskID).first)
    let start = try Fixtures.november(move.to.day, hour: move.to.hour)

    await setup.coordinator.move(item.planItem, to: start)
    await setup.coordinator.refresh()

    #expect(try await setup.undone(of: taskID).map(\.scheduledAt) == [start])
}

@Test(.tags(.toVerify)) func aTaskMovedToALaterDayThatIsDoneTodayGoesToTheLogAndLeavesThatDay() async throws {
    // Sheet row 188
    let (setup, sheets) = try await setupWithSheets()
    let six = try Fixtures.november(11, hour: 18)
    await setup.coordinator.move(try #require(try await setup.undone(of: sheets.id).first).planItem, to: six)

    try await setup.coordinator.markDone(sheets.id)

    #expect(await setup.repository.taskLog().contains { $0.taskID == sheets.id && $0.scheduledAt == six })
    #expect(try await setup.undone(of: sheets.id).allSatisfy { $0.day != (try Fixtures.november(11)) })
}

@Test func finishingOneSubtaskOfATaskMovedOnALaterDayKeepsItsOtherSubtasksThere() async throws {
    // Sheet row 189
    let bed = try bedSheets()
    let setup = try Setup(tasks: [bed])
    await setup.repository.setLog(try doneYesterday(bed))
    await setup.coordinator.start()
    let before = try await setup.undone(of: bed.id)
    await setup.coordinator.move(before[0].planItem, to: try Fixtures.november(11, hour: 18))
    let moved = try await setup.undone(of: bed.id)

    try await setup.coordinator.record(.done, on: moved[0].planItem)

    let after = try await setup.undone(of: bed.id)
    #expect(after.map(\.subtaskID) == [moved[1].subtaskID])
    #expect(after.map(\.scheduledAt) == [moved[1].scheduledAt])
}

// MARK: Placed by the user

@Test func aSubtaskDoneLateLeavesTheNextOneWhereTheUserPutIt() async throws {
    // Sheet row 193
    let bed = try bedSheets()
    let setup = try Setup(tasks: [bed])
    await setup.coordinator.start()
    let before = try await setup.undone(of: bed.id)
    let afternoon = try Fixtures.november(7, hour: 14)
    await setup.coordinator.move(try #require(before.last).planItem, to: afternoon)
    setup.clock.set(try Fixtures.november(7, hour: 13, minute: 30))

    try await setup.coordinator.record(.done, on: before[0].planItem)

    #expect(try await setup.undone(of: bed.id).map(\.scheduledAt) == [afternoon])
}

@Test func notTodayPushesTomorrowsTasksLaterAroundTheOneTheUserMoved() async throws {
    // Sheet row 194
    let plants = try Fixtures.task(1, "Plants")
    let early = try Fixtures.task(2, "Early", rank: 1)
    let byUser = try Fixtures.task(3, "By user", rank: 2)
    let tomorrow = [
        try #require(early.schedulerSet(setID: UUID(), scheduledAt: try Fixtures.november(8, hour: 7))),
        try #require(byUser.schedulerSet(setID: UUID(), scheduledAt: try Fixtures.november(8, hour: 7, minute: 30))).with(placement: .user)
    ]
    let setup = try Setup(tasks: [plants, early, byUser], list: tomorrow)
    await setup.coordinator.start()
    let today = try #require(try await setup.undone(of: plants.id).first)

    try await setup.coordinator.record(.notToday, on: today.planItem)

    let kept = await setup.kept()
    #expect(try #require(kept.first { $0.taskID == byUser.id }).scheduledAt == (try Fixtures.november(8, hour: 7, minute: 30)))
    #expect(try #require(kept.first { $0.taskID == plants.id }).day == (try Fixtures.november(8)))
    #expect(try #require(kept.first { $0.taskID == early.id }).scheduledAt >= (try Fixtures.november(8, hour: 7, minute: 30)))
}

@Test func notTodayNeverPutsATaskOverATaskThatStartedBeforeIt() async throws {
    // Sheet row 4
    let plants = try Fixtures.task(1, "Plants")
    var dinner = try Fixtures.task(2, "Dinner", rank: 1, cadence: nil, steps: [
        Subtask(id: try Fixtures.identifier(200), name: "Dinner", duration: 45 * 60)
    ])
    let dinnerStart = try Fixtures.november(8, hour: 17, minute: 30)
    dinner.schedule = .onceBetween(start: nil, end: nil)
    // Dinner is movable: the scheduler put it over the meeting, so the meeting never moves it.
    let dinnerSet = try #require(dinner.schedulerSet(setID: UUID(), scheduledAt: dinnerStart)).with(placement: .overMeeting)
    // Tomorrow is taken until 18:00, so without Dinner the earliest time that fits Plants is 18:00.
    let busyUntilSix = CalendarEvent(interval: DateInterval(start: try Fixtures.november(8), end: try Fixtures.november(8, hour: 18)))
    let setup = try Setup(tasks: [plants, dinner], list: [dinnerSet], events: [busyUntilSix])
    await setup.coordinator.start()
    let today = try #require(try await setup.undone(of: plants.id).first)

    try await setup.coordinator.record(.notToday, on: today.planItem)

    let moved = try #require(try await setup.undone(of: plants.id).first)
    #expect(moved.scheduledAt >= (try Fixtures.november(8, hour: 18, minute: 15)))
}

@Test func aTaskAddedToTodayByTheUserIsMarkedPlacedByTheUser() async throws {
    // Sheet row 195
    let task = try Fixtures.task(9, "Meal prep", rank: 2, cadence: .every(1, .day), requirements: Requirements(weekdays: [.sunday]))
    let setup = try Setup(tasks: [try Fixtures.task(1, "Plants"), task])
    await setup.coordinator.start()

    await setup.coordinator.addToToday(task.id)

    #expect(try await setup.undone(of: task.id).map(\.placement) == [.user])
}
