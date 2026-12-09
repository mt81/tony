import Foundation
import Testing
@testable import TonyCore

// Days are days of November 2026; a scene starts on Saturday 7 at 7:00, free all day at home.

private func scheduled(_ task: TonyTask, day: Int, hour: Int, minute: Int = 0, byUser: Bool = false) throws -> SchedulerTask {
    let set = try #require(task.schedulerSet(setID: UUID(), scheduledAt: try Fixtures.november(day, hour: hour, minute: minute)))
    return set.with(placement: byUser ? .user : .scheduler)
}

private func meeting(day: Int, from start: (hour: Int, minute: Int), to end: (hour: Int, minute: Int)) throws -> DateInterval {
    DateInterval(
        start: try Fixtures.november(day, hour: start.hour, minute: start.minute),
        end: try Fixtures.november(day, hour: end.hour, minute: end.minute)
    )
}

private func scene(_ tasks: [TonyTask], _ list: [SchedulerTask], meetings: [DateInterval]) throws -> SchedulerScene {
    var scene = try SchedulerScene(tasks)
    scene.list = list
    scene.busyIntervals = meetings
    return scene
}

struct Slot: Sendable, Hashable {
    var day: Int
    var hour: Int
    var minute = 0
    var byUser = false
}

struct MeetingReplanCase: Sendable, CustomTestStringConvertible {
    var testDescription: String
    /// Where the tasks are, in rank order.
    var before: [Slot]
    var meeting: (day: Int, from: (hour: Int, minute: Int), to: (hour: Int, minute: Int))
    var after: [Slot]
}

private let meetingReplanCases = [
    MeetingReplanCase(
        testDescription: "tomorrow, closer before",
        before: [Slot(day: 8, hour: 8), Slot(day: 8, hour: 10), Slot(day: 9, hour: 10), Slot(day: 8, hour: 14, byUser: true)],
        meeting: (8, (10, 0), (11, 0)),
        after: [Slot(day: 8, hour: 8), Slot(day: 8, hour: 9, minute: 30), Slot(day: 9, hour: 10), Slot(day: 8, hour: 14)]
    ),
    MeetingReplanCase(
        testDescription: "on a later day, closer after",
        before: [Slot(day: 8, hour: 10), Slot(day: 14, hour: 10), Slot(day: 15, hour: 10)],
        meeting: (14, (9, 0), (10, 15)),
        after: [Slot(day: 8, hour: 10), Slot(day: 14, hour: 10, minute: 15), Slot(day: 15, hour: 10)]
    ),
    MeetingReplanCase(
        testDescription: "today, later on",
        before: [Slot(day: 7, hour: 8), Slot(day: 7, hour: 14), Slot(day: 8, hour: 10)],
        meeting: (7, (13, 45), (15, 0)),
        after: [Slot(day: 7, hour: 8), Slot(day: 7, hour: 13, minute: 15), Slot(day: 8, hour: 10)]
    )
]

@Test(arguments: meetingReplanCases)
func aMeetingAddedOverAScheduledSubtaskMovesOnlyThatTaskToTheNearestFreeTime(replan: MeetingReplanCase) throws {
    // Sheet row 24
    let tasks = try replan.before.indices.map { try Fixtures.task($0 + 1, "Task \($0 + 1)", rank: $0) }
    let list = try zip(tasks, replan.before).map { try scheduled($0, day: $1.day, hour: $1.hour, minute: $1.minute, byUser: $1.byUser) }
    let overlapped = try meeting(day: replan.meeting.day, from: replan.meeting.from, to: replan.meeting.to)

    let result = try scene(tasks, list, meetings: [overlapped]).schedule()

    for (task, slot) in zip(tasks, replan.after) {
        #expect(try result.set(of: task.id)[0].isAt(slot.day, hour: slot.hour, minute: slot.minute))
    }
}

struct NearestCase: Sendable, CustomTestStringConvertible {
    var testDescription: String
    var meeting: (from: (hour: Int, minute: Int), to: (hour: Int, minute: Int))
    var expected: (hour: Int, minute: Int)
}

private let nearestCases = [
    // Free until 13:30 (latest start 13:00, 2 h away) and from 15:30 (30 min away).
    NearestCase(testDescription: "closer after", meeting: ((13, 30), (15, 30)), expected: (15, 30)),
    // Latest start before is 14:00, the first after is 16:00: both 1 h away.
    NearestCase(testDescription: "a tie", meeting: ((14, 30), (16, 0)), expected: (14, 0))
]

@Test(arguments: nearestCases)
func aTaskAMeetingCoversGoesToTheClosestFreeTimeEarlierOnATie(nearest: NearestCase) throws {
    // Sheet row 209
    let task = try Fixtures.task(1, "Chore")
    let covered = try meeting(day: 8, from: nearest.meeting.from, to: nearest.meeting.to)

    let result = try scene([task], [try scheduled(task, day: 8, hour: 15)], meetings: [covered]).schedule()

    #expect(try result.set(of: task.id)[0].isAt(8, hour: nearest.expected.hour, minute: nearest.expected.minute))
}

@Test func aMeetingAddedTodayOverATaskWithNothingElseFittingTodayMovesItToTheNearestFreeTimeTheNextDay() throws {
    // Sheet row 140
    let tasks = [try Fixtures.task(1, "Before", rank: 0), try Fixtures.task(2, "Over", rank: 1), try Fixtures.task(3, "Tomorrow", rank: 2)]
    let list = [
        try scheduled(tasks[0], day: 7, hour: 8, byUser: true),
        try scheduled(tasks[1], day: 7, hour: 10),
        try scheduled(tasks[2], day: 8, hour: 10)
    ]
    // The meeting takes the rest of today; Before stays where the user put it.
    let result = try scene(tasks, list, meetings: [try meeting(day: 7, from: (7, 0), to: (23, 59))]).schedule()
    let over = try #require(result.set(of: tasks[1].id).first)
    let tomorrow = try #require(result.set(of: tasks[2].id).first)

    #expect(try result.set(of: tasks[0].id)[0].isAt(7, hour: 8))
    #expect(over.day == (try Fixtures.november(8)))
    #expect(try tomorrow.isAt(8, hour: 10))
    #expect(!over.interval.overlaps(tomorrow.interval))
}

@Test func aDayModeTurnedOffPlacesEveryMovableTaskAgainFromNowSoTheDayFillsItsRemainingTime() throws {
    // Sheet row 30
    let tasks = [try Fixtures.task(1, "First", rank: 0), try Fixtures.task(2, "Second", rank: 1)]
    var scene = try scene(tasks, [try scheduled(tasks[0], day: 7, hour: 14), try scheduled(tasks[1], day: 7, hour: 16)], meetings: [])
    scene.modes = [try Fixtures.november(7): .skip]
    scene.list = try scene.schedule()
    #expect(scene.list.map(\.day) == [try Fixtures.november(8), try Fixtures.november(8)])

    scene.modes = [:]
    #expect(try scene.schedule() == scene.list)
    scene.replanFrom = scene.now
    let result = try scene.schedule()
    let first = try #require(result.set(of: tasks[0].id).first)
    let second = try #require(result.set(of: tasks[1].id).first)

    #expect(first.day == (try Fixtures.november(7)))
    #expect(second.day == (try Fixtures.november(7)))
    #expect(first.scheduledAt < second.scheduledAt)
    #expect(first.scheduledAt < (try Fixtures.november(7, hour: 14)))
}

@Test func aSubtaskTheUserMovedStaysWhereTheyPutItWhenAMeetingIsAddedOverIt() throws {
    // Sheet row 182
    let task = try Fixtures.task(1, "Moved")
    let moved = try scheduled(task, day: 8, hour: 10, byUser: true)

    #expect(try scene([task], [moved], meetings: [try meeting(day: 8, from: (9, 30), to: (11, 0))]).schedule() == [moved])
}
