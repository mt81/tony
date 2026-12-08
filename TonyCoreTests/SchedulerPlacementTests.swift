import Foundation
import Testing
@testable import TonyCore

/// The laundry day is Monday 2 November 2026, a home working day: up at 8:30, work 9:00 to 17:00,
/// three meetings back to back from 10:00 to 11:00 and one at 13:00.
private func laundryDay(at hour: Int, laundry: TonyTask? = nil) throws -> SchedulerScene {
    var scene = try SchedulerScene([try laundry ?? Fixtures.dueLaundry()], day: 2, hour: hour)
    scene.routine.wakeTime = DateComponents(hour: 8, minute: 30)
    scene.busyIntervals = [
        DateInterval(start: try Fixtures.november(2, hour: 10), duration: 20 * 60),
        DateInterval(start: try Fixtures.november(2, hour: 10, minute: 20), duration: 20 * 60),
        DateInterval(start: try Fixtures.november(2, hour: 10, minute: 40), duration: 20 * 60),
        DateInterval(start: try Fixtures.november(2, hour: 13), duration: 30 * 60)
    ]
    return scene
}

private func starts(_ set: [SchedulerTask]) -> [Date] {
    set.map(\.scheduledAt)
}

@Test func laundryDayIsLoadBeforeWorkMoveAtLunchFoldInTheEvening() throws {
    // Sheet row 86
    let scene = try laundryDay(at: 7)

    let set = try scene.schedule().flattened

    // The waits are not on the day: the next subtask comes at the first free time after its wait.
    #expect(set.map(\.name) == scene.tasks[0].steps.map(\.name))
    #expect(starts(set) == [try Fixtures.november(2, hour: 8, minute: 30), try Fixtures.november(2, hour: 12, minute: 30), try Fixtures.november(2, hour: 17)])
}

@Test func schedulingAgainAtTwoOnLaundryDayKeepsEverySubtaskAtItsTime() throws {
    // Sheet row 87
    var scene = try laundryDay(at: 7)
    scene.list = try scene.schedule()
    var later = try laundryDay(at: 14)
    later.list = scene.list

    #expect(starts(try later.schedule().flattened) == starts(scene.list.flattened))
}

private func laundryWithAnHourToWait() throws -> TonyTask {
    var laundry = try Fixtures.dueLaundry()
    laundry.steps[0].minimumGapToNextStep = 60 * 60
    return laundry
}

@Test func aSubtaskDoneLateMovesTheNextOneToAfterItsWait() async throws {
    // Sheet row 88
    let laundry = try laundryWithAnHourToWait()
    let planned = try #require(laundry.schedulerSet(setID: UUID(), scheduledAt: try Fixtures.november(2)))
    let times = [try Fixtures.november(2, hour: 8, minute: 30), try Fixtures.november(2, hour: 12, minute: 30), try Fixtures.november(2, hour: 17)]
    let set = zip(planned.chain, times).map { $0.with(scheduledAt: $1) }
    let setup = try Setup(routine: Fixtures.routine(), day: 2, hour: 12, tasks: [laundry], list: [try #require(SchedulerTask.linked(set))])

    try await setup.coordinator.record(.done, on: set[0].planItem)

    let move = try #require(await setup.kept().first { $0.subtaskID == laundry.steps[1].id })
    #expect(try move.isAt(2, hour: 13))
}

@Test func laterMovesASubtaskToTheNextBlockThatFits() async throws {
    // Sheet row 90
    let task = try Fixtures.task(1, "Plants", cadence: .every(1, .day))
    let setup = try Setup(routine: Fixtures.routine(), day: 2, tasks: [task])
    await setup.coordinator.start()
    let planned = try #require(try await setup.undone(of: task.id).first)

    try await setup.coordinator.record(.later, on: planned.planItem)

    // Work is not free time: the next block is the lunch break.
    let moved = try #require(await setup.kept().first)
    #expect(try planned.isAt(2, hour: 8))
    #expect(try moved.isAt(2, hour: 12, minute: 30))
}

@Test func notTodayMovesTheUndoneSubtasksTogetherToTheNextDayThatFits() async throws {
    // Sheet row 91
    let laundry = try Fixtures.dueLaundry()
    let setup = try Setup(routine: Fixtures.routine(), day: 2, tasks: [laundry])
    await setup.coordinator.start()
    let load = try #require(try await setup.undone(of: laundry.id).first)

    try await setup.coordinator.record(.notToday, on: load.planItem)

    // Tuesday to Thursday are office days, and laundry needs home.
    let set = await setup.kept().set(of: laundry.id)
    #expect(set.map(\.name) == laundry.steps.map(\.name))
    #expect(try set.allSatisfy { $0.day == (try Fixtures.november(6)) })
    #expect(set.map(\.scheduledAt) == set.map(\.scheduledAt).sorted())
}

@Test func aNewSetThatCannotAllFitTodayInOrderGoesWholeToTheNextDayThatFits() throws {
    // Sheet row 92
    let laundry = try Fixtures.dueLaundry()
    // At 22:30 the move to the dryer would come after the evening.
    let scene = try SchedulerScene([laundry], hour: 22, minute: 30)

    let set = try scene.schedule().set(of: laundry.id)

    #expect(set.count == 3)
    #expect(try set.allSatisfy { $0.day == (try Fixtures.november(8)) })
}

@Test func subtasksOfTwoTasksDoNotOverlap() throws {
    // Sheet row 93
    let tasks = try (1...2).map { try Fixtures.task($0, "Task \($0)", rank: $0) }

    let planned = try SchedulerScene(tasks).schedule().flattened.sorted { $0.scheduledAt < $1.scheduledAt }

    #expect(planned.count == 2)
    #expect(planned[0].scheduledAt == (try Fixtures.november(7, hour: 7)))
    #expect(planned[1].scheduledAt >= planned[0].interval.end)
}

@Test func aSubtaskDoneEarlyKeepsTheRestOfTheDayAndLeavesItsSlotEmpty() async throws {
    // Sheet row 94
    let setup = try Setup()
    await setup.coordinator.start()
    let plants = try #require(try await setup.undone(of: setup.tasks[0].id).first)
    let vacuum = try #require(try await setup.undone(of: setup.tasks[1].id).first)
    setup.clock.set(plants.scheduledAt.addingTimeInterval(5 * 60))

    try await setup.coordinator.record(.done, on: plants.planItem)

    let kept = await setup.kept()
    #expect(kept.first { $0.taskID == vacuum.taskID }?.scheduledAt == vacuum.scheduledAt)
    #expect(kept.allSatisfy { !$0.interval.overlaps(plants.interval) })
}

@Test func theSchedulerListSavedAndReadBackIsTheSame() throws {
    // Sheet row 95
    let list = try laundryDay(at: 7).schedule()

    let data = try JSONEncoder().encode(list)

    #expect(try JSONDecoder().decode([SchedulerTask].self, from: data) == list)
}

// MARK: Lunch and reasons

@Test func anActiveSubtaskOnAWorkingDayAtHomeGoesAtLunch() throws {
    // Sheet row 96
    let call = Subtask(id: try Fixtures.identifier(100), name: "Call", duration: 30 * 60, requirements: Requirements(windows: [.workday]))
    let task = try Fixtures.task(1, "Call", steps: [call])

    // Friday 6 November, lunch from 12:30 to 13:30.
    let set = try SchedulerScene([task], day: 6).schedule().set(of: task.id)

    #expect(try #require(set.first).isAt(6, hour: 12, minute: 30))
}

@Test func aSubtaskAwayFromMeetingsAndWithoutAnEveningNeedIsAnEarliestFit() throws {
    // Sheet row 97
    let scene = try SchedulerScene([try Fixtures.task(1, "Vacuum")])
    let placed = try #require(try scene.schedule().first)

    #expect(Scheduler.reason(for: placed, in: try scene.input().days[0]) == .earliestFit)
}
