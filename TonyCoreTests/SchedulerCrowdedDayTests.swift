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

@Test func aSetWithNoRoomOnItsDueDayPushesTheLowestPriorityMovableTasksOffAndTakesTheirPlace() throws {
    // Sheet row 197
    let first = try Fixtures.task(2, "First", rank: 1, steps: hours(10))
    let second = try Fixtures.task(3, "Second", rank: 2, steps: hours(10))
    let plants = try plants()
    // First fills 7:00 to 17:00, Second 17:00 to 3:00 the next day: no free time left on Saturday.
    let scene = try scene(plants, [(first, 7, 7, false), (second, 7, 17, false)])

    let list = try scene.schedule()

    #expect(try list.set(of: plants.id)[0].isAt(7, hour: 17))
    #expect(try list.set(of: first.id)[0].isAt(7, hour: 7))
    #expect(list.set(of: second.id)[0].day == (try Fixtures.november(8)))
}

@Test func aSetWithNoRoomEvenWithEveryMovableTaskOffGoesToTheNextDayWithFreeTime() throws {
    // Sheet row 198
    let blocker = try Fixtures.task(2, "Blocker", steps: hours(16))
    let movable = try Fixtures.task(3, "Movable", rank: 1, steps: hours(1))
    let plants = try plants()
    // The blocker holds 7:00 to 23:00 where the user put it; one hour is left, and Plants needs two.
    let scene = try scene(plants, [(blocker, 7, 7, true), (movable, 7, 23, false)])

    let list = try scene.schedule()

    #expect(try list.set(of: plants.id)[0].isAt(8, hour: 7))
    #expect(try list.set(of: movable.id)[0].isAt(7, hour: 23))
}

@Test func aSetWithAnEndDateGoesStraightOverTasksOnItsDueDayWhenItsLastDayHasNoRoom() throws {
    // Sheet row 198
    let saturday = try Fixtures.task(2, "Saturday", steps: hours(10))
    let sunday = try Fixtures.task(3, "Sunday", steps: hours(24))
    let plants = try plants(by: try Fixtures.november(8, hour: 20))
    // Sunday is taken whole where the user put it; Saturday is free from 17:00, but the set goes over the first 10 hours.
    let scene = try scene(plants, [(saturday, 7, 7, true), (sunday, 8, 0, true)])

    let list = try scene.schedule()

    #expect(try list.set(of: plants.id)[0].isAt(7, hour: 7))
    #expect(Scheduler.days(of: list, input: try scene.input()).days.flatMap(\.plan.items).first { $0.taskID == plants.id }?.overlaps == true)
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

@Test func aSetWithAnEndDateIsNotPushedPastItAndTheNextLowestPriorityOneIsPushed() throws {
    // Sheet row 203
    let low = try Fixtures.task(2, "Low", rank: 2, cadence: nil, steps: hours(10), mustHappenBy: try Fixtures.november(7, hour: 23))
    let middle = try Fixtures.task(3, "Middle", rank: 1, cadence: nil, steps: hours(10), mustHappenBy: try Fixtures.november(20))
    let plants = try plants()
    // Middle holds 7:00 to 17:00, Low 17:00 to 3:00: Low would end past its end date on Sunday, so Middle goes.
    let scene = try scene(plants, [(middle, 7, 7, false), (low, 7, 17, false)])

    let list = try scene.schedule()

    #expect(try list.set(of: plants.id)[0].isAt(7, hour: 7))
    #expect(try list.set(of: low.id)[0].isAt(7, hour: 17))
    #expect(list.set(of: middle.id)[0].day == (try Fixtures.november(8)))
}
