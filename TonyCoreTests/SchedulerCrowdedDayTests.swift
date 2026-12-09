import Foundation
import Testing
@testable import TonyCore

// Days are days of November 2026; a scene starts on Saturday 7 at 7:00 with every day at home, and "Plants" fits no day
// by its requirements, so it goes where nothing fits.

private func hours(_ count: Int) -> [Subtask] {
    [Subtask(id: UUID(), name: "Work", duration: TimeInterval(count) * 3600)]
}

private func plants(by end: Date? = nil) throws -> TonyTask {
    try Fixtures.task(1, "Plants", cadence: end == nil ? .every(5, .day) : nil, requirements: Requirements(location: .office), steps: hours(2), mustHappenBy: end)
}

private func placed(_ task: TonyTask, day: Int, hour: Int, byUser: Bool = false) throws -> SchedulerTask {
    let set = try #require(task.schedulerSet(setID: UUID(), scheduledAt: try Fixtures.november(day, hour: hour)))
    return set.with(placement: byUser ? .user : .scheduler)
}

/// Plants and the tasks already placed, in a week with no office day.
private func scene(_ plants: TonyTask, _ others: [(task: TonyTask, day: Int, hour: Int, byUser: Bool)]) throws -> SchedulerScene {
    var scene = try SchedulerScene([plants] + others.map(\.task))
    scene.takeWeekOff()
    scene.list = try others.map { try placed($0.task, day: $0.day, hour: $0.hour, byUser: $0.byUser) }
    return scene
}

/// Saturday and Sunday are taken whole by tasks the user placed, and a meeting is on Saturday from 7:00 to 8:00.
private func noFreeTimeByTheEndDate() throws -> (scene: SchedulerScene, plants: TonyTask, meeting: DateInterval) {
    let saturday = try Fixtures.task(2, "Saturday", steps: hours(17))
    let sunday = try Fixtures.task(3, "Sunday", steps: hours(24))
    let plants = try plants(by: try Fixtures.november(8, hour: 20))
    var scene = try scene(plants, [(saturday, 7, 7, true), (sunday, 8, 0, true)])
    let meeting = DateInterval(start: try Fixtures.november(7, hour: 7), end: try Fixtures.november(7, hour: 8))
    scene.busyIntervals = [meeting]
    return (scene, plants, meeting)
}

@Test func aSetWithNoDayWithFreeTimeByItsEndDateGoesOverTasksOnItsDueDayNeverOverAMeeting() throws {
    // Sheet row 199
    let (scene, plants, meeting) = try noFreeTimeByTheEndDate()

    let list = try scene.schedule()
    let days = Scheduler.days(of: list, input: try scene.input()).days

    let set = list.set(of: plants.id)
    // The hour after the meeting is a block of its own, too short for two hours.
    #expect(try set[0].isAt(7, hour: 9))
    #expect(!set[0].interval.overlaps(meeting))
    let items = days.flatMap(\.plan.items)
    #expect(items.filter(\.overlaps).count == 2)
    #expect(items.first { $0.taskID == plants.id }?.overlaps == true)
}

@Test func aTaskTheSchedulerPutOverAnotherTaskStaysThereOnTheNextRun() throws {
    // Sheet row 200
    var (scene, _, _) = try noFreeTimeByTheEndDate()
    scene.list = try scene.schedule()

    #expect(try scene.schedule() == scene.list)
}

@Test func aSetWhoseDueDayIsAllMeetingsIsPutOverTheMeetingAndTheNextRunDoesNotReplan() throws {
    // Sheet row 202
    let plants = try plants(by: try Fixtures.november(7, hour: 20))
    var scene = try SchedulerScene([plants])
    scene.takeWeekOff()
    scene.busyIntervals = [try Fixtures.busyDay(7)]

    let list = try scene.schedule()
    let placed = try #require(list.first)

    #expect(try placed.isAt(7, hour: 7))
    #expect(placed.placement == .overMeeting)
    #expect(Scheduler.days(of: list, input: try scene.input()).days.flatMap(\.plan.items).allSatisfy(\.overlaps))
    scene.list = list
    #expect(try scene.schedule() == list)
}
