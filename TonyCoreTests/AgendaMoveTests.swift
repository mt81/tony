import Foundation
import Testing
@testable import TonyCore

// Days are days of November 2026; the scene is Saturday 7 at 12:00.

private func moved(_ task: SchedulerTask, to start: Date, among list: [SchedulerTask], meetings: [DateInterval] = []) throws -> [SchedulerTask] {
    var scene = try SchedulerScene([], hour: 12)
    scene.list = list
    scene.busyIntervals = meetings
    let input = try scene.input()
    return Agenda(days: input.days, sets: TaskSets(heads: list), now: input.now, calendar: input.calendar).moved(task, to: start)
}

private func placed(_ number: Int, day: Int, hour: Int) throws -> SchedulerTask {
    let task = try Fixtures.task(number, "Task \(number)")
    return try #require(task.schedulerSet(setID: UUID(), scheduledAt: try Fixtures.november(day, hour: hour)))
}

@Test func aSubtaskMovedIntoThePastStaysWhereTheUserPutIt() throws {
    // Sheet row 161
    let task = try placed(1, day: 7, hour: 14)
    let start = try Fixtures.november(7, hour: 9)

    let result = try moved(task, to: start, among: [task])

    #expect(result.map(\.scheduledAt) == [start])
    #expect(result.allSatisfy { $0.placement == .user })
}

struct MoveOntoMeeting: Sendable, CustomTestStringConvertible {
    var testDescription: String
    var from: (day: Int, hour: Int)
    /// The meeting runs for an hour from `hour:00` on `day`; the subtask is put 15 minutes into it.
    var meeting: (day: Int, hour: Int)
}

private let movesOntoAMeeting = [
    MoveOntoMeeting(testDescription: "the same day", from: (7, 14), meeting: (7, 16)),
    MoveOntoMeeting(testDescription: "a later day", from: (8, 10), meeting: (9, 10))
]

@Test(arguments: movesOntoAMeeting)
func aSubtaskMovedOntoAMeetingStaysOverTheMeeting(move: MoveOntoMeeting) throws {
    // Sheet row 162
    let task = try placed(1, day: move.from.day, hour: move.from.hour)
    let start = try Fixtures.november(move.meeting.day, hour: move.meeting.hour, minute: 15)
    let meeting = DateInterval(start: try Fixtures.november(move.meeting.day, hour: move.meeting.hour), duration: 3600)

    #expect(try moved(task, to: start, among: [task], meetings: [meeting]).map(\.scheduledAt) == [start])
}

@Test func aSubtaskMovedOntoAnotherTasksSubtaskStaysOverIt() throws {
    // Sheet row 163
    let task = try placed(1, day: 7, hour: 14)
    let other = try placed(2, day: 7, hour: 16)
    let start = try Fixtures.november(7, hour: 16, minute: 10)

    #expect(try moved(task, to: start, among: [task, other]).map(\.scheduledAt) == [start])
}

@Test func theLaterSubtasksOfAMovedSubtaskShiftWithItKeepingTheirOrderAndWaits() throws {
    // Sheet row 160
    let laundry = try Fixtures.dueLaundry()
    let set = try #require(laundry.schedulerSet(setID: UUID(), scheduledAt: try Fixtures.november(7, hour: 13)))
    let times = [try Fixtures.november(8, hour: 8, minute: 30), try Fixtures.november(8, hour: 12, minute: 30), try Fixtures.november(8, hour: 17)]
    let tasks = zip(set.chain, times).map { $0.with(scheduledAt: $1) }
    let start = try Fixtures.november(9, hour: 9)
    let shift = start.timeIntervalSince(times[1])

    let result = try moved(tasks[1], to: start, among: [try #require(SchedulerTask.linked(tasks))])

    #expect(result.map(\.id) == [tasks[1].id, tasks[2].id])
    #expect(result.map(\.scheduledAt) == [times[1].addingTimeInterval(shift), times[2].addingTimeInterval(shift)])
    #expect(result.allSatisfy { $0.placement == .user })
}
