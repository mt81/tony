import Foundation
import Testing
@testable import TonyCore

// Days are days of November 2026; a setup starts on Saturday 7 at 8:00, a free day at home.

/// No floor and no evening reserve: every due task fits today, so only the day mode decides.
private func lenient() throws -> SchedulerConfiguration {
    var configuration = try Fixtures.configuration()
    configuration.energy.minimumChargePercent = 0
    configuration.energy.minimumBedtimeChargePercent = 0
    return configuration
}

/// Plants and Vacuum (30 minutes), then four tasks of 2.5 hours and no effort ranked after them, on a free Saturday:
/// 16 hours free between waking and bedtime, so half is 8 hours.
private func busySaturday() throws -> [TonyTask] {
    let longer = try (3...6).map { number in
        var task = try Fixtures.task(number, "Task \(number)", rank: number, steps: [Subtask(id: try Fixtures.identifier(number * 100), name: "Task \(number)", duration: 150 * 60)])
        task.effort = Effort(physical: .none, mental: .none, feeling: .neutral)
        return task
    }
    return [try Fixtures.task(1, "Plants", rank: 0), try Fixtures.task(2, "Vacuum", rank: 1)] + longer
}

private func tasksToday(_ planned: PlannedDay) -> Set<UUID> {
    Set(planned.plan.undone.map(\.taskID))
}

@Test func keepLighterKeepsTasksByScoreWhileTheyFitInHalfTheFreeTimeAndMovesTheRestToTheNextDayThatFits() async throws {
    // Sheet row 150
    let tasks = try busySaturday()
    let setup = try Setup(configuration: lenient(), tasks: tasks)
    await setup.coordinator.start()
    #expect(tasksToday(try await setup.current()) == Set(tasks.map(\.id)))

    await setup.coordinator.setMode(.lighter)
    let after = try await setup.current()

    // 0.5 + 0.5 + 2.5 + 2.5 hours fill 6 of the 8 hours; a fifth task would not fit.
    #expect(after.mode == .lighter)
    #expect(tasksToday(after) == Set(tasks.prefix(4).map(\.id)))
    for task in tasks.dropFirst(4) {
        #expect(try await setup.undone(of: task.id).map(\.day) == [try Fixtures.november(8)])
    }
}

@Test func keepLighterCountsATaskAlreadyDoneThatDayTowardTheHalf() async throws {
    // Sheet row 151
    let tasks = try busySaturday()
    let setup = try Setup(configuration: lenient(), tasks: tasks)
    // Task 3 was done before 8:00: its 2.5 hours count, so only 5.5 of the 8 hours are left.
    await setup.repository.setLog([Fixtures.done(taskID: tasks[2].id, at: try Fixtures.november(7, hour: 7, minute: 55), duration: 150 * 60)])
    await setup.coordinator.start()

    await setup.coordinator.setMode(.lighter)

    #expect(tasksToday(try await setup.current()) == Set([tasks[0], tasks[1], tasks[3]].map(\.id)))
}

@Test func keepLighterReplacesSkipOnTheSameDay() async throws {
    // Sheet row 154
    let setup = try Setup(configuration: lenient(), tasks: try busySaturday())
    await setup.coordinator.start()

    await setup.coordinator.setMode(.skip)
    await setup.coordinator.setMode(.lighter)

    #expect(try await setup.current().mode == .lighter)
    #expect(await setup.repository.dayModes() == [try Fixtures.november(7): .lighter])
}

@Test func aDayModeIsStillSetWhenTheAppComesBack() async throws {
    // Sheet row 156
    let setup = try Setup()
    await setup.coordinator.start()
    await setup.coordinator.setMode(.skip)
    let skipped = try await setup.current()

    setup.clock.set(try Fixtures.november(7, hour: 10))
    await setup.coordinator.refresh()
    let after = try await setup.current()

    #expect(after.mode == .skip)
    #expect(after.days == skipped.days)
}

@Test func replanRunsTheSchedulerAgain() async throws {
    // Sheet row 157
    let setup = try Setup()
    await setup.coordinator.start()
    setup.clock.set(try Fixtures.november(7, hour: 10))

    await setup.coordinator.replan()

    #expect(try await setup.current().plannedAt == (try Fixtures.november(7, hour: 10)))
}

@Test(arguments: [DayMode.skip, .lighter])
func aSubtaskTheUserMovedStaysOnItsDayWhenAModeIsTurnedOnForIt(mode: DayMode) async throws {
    // Sheet row 192
    let setup = try Setup(configuration: lenient())
    await setup.coordinator.start()
    let vacuum = try #require(try await setup.undone(of: setup.tasks[1].id).first)
    let afternoon = try Fixtures.november(7, hour: 15)
    await setup.coordinator.move(vacuum.planItem, to: afternoon)

    await setup.coordinator.setMode(mode)

    #expect(try await setup.undone(of: setup.tasks[1].id).map(\.scheduledAt) == [afternoon])
}
