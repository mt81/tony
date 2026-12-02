import Foundation
import Testing
@testable import TonyCore

/// Where a dragged step can be dropped on Saturday 7 November at 9:00, with a meeting from 10:00 to 11:00: a 30-minute step
/// fits anywhere not before now and not on the meeting.
@Test(arguments: [
    (hour: 9, minute: 0, canGo: true),
    (hour: 9, minute: 30, canGo: true),
    (hour: 11, minute: 0, canGo: true),
    (hour: 8, minute: 0, canGo: false),
    (hour: 8, minute: 45, canGo: false),
    (hour: 10, minute: 30, canGo: false),
    (hour: 9, minute: 45, canGo: false),
])
func aStepCanBeDroppedOnlyWhereItIsNotPastAndNotOnAMeeting(hour: Int, minute: Int, canGo: Bool) throws {
    let task = try Fixtures.task(1, "Plants")
    let step = try #require(task.steps.first)
    let meeting = DateInterval(start: try Fixtures.november(7, hour: 10), end: try Fixtures.november(7, hour: 11))
    let context = try Fixtures.dayContext(day: 7, routine: .standard, busyIntervals: [meeting])
    let item = DayPlan.Item(taskID: task.id, stepID: step.id, interval: DateInterval(start: try Fixtures.november(7, hour: 15), duration: step.duration), reason: .earliestFit)

    let result = Planner.canMove(
        item,
        to: try Fixtures.november(7, hour: hour, minute: minute),
        in: DayPlan(items: [item]),
        tasks: [task],
        context: context,
        now: try Fixtures.november(7, hour: 9)
    )

    #expect(result == canGo)
}

/// Another active task from 12:00 to 12:30 blocks a spot that overlaps it, as it does when the step is moved.
@Test(arguments: [
    (hour: 12, minute: 0, canGo: false),
    (hour: 11, minute: 45, canGo: false),
    (hour: 12, minute: 30, canGo: true),
    (hour: 11, minute: 30, canGo: true),
])
func aStepCannotBeDroppedOnAnotherActiveStep(hour: Int, minute: Int, canGo: Bool) throws {
    let task = try Fixtures.task(1, "Plants")
    let other = try Fixtures.task(2, "Gym")
    let step = try #require(task.steps.first)
    let otherStep = try #require(other.steps.first)
    let context = try Fixtures.dayContext(day: 7, routine: .standard)
    let item = DayPlan.Item(taskID: task.id, stepID: step.id, interval: DateInterval(start: try Fixtures.november(7, hour: 15), duration: step.duration), reason: .earliestFit)
    let blocker = DayPlan.Item(taskID: other.id, stepID: otherStep.id, interval: DateInterval(start: try Fixtures.november(7, hour: 12), duration: 30 * 60), reason: .earliestFit)

    let result = Planner.canMove(
        item,
        to: try Fixtures.november(7, hour: hour, minute: minute),
        in: DayPlan(items: [item, blocker]),
        tasks: [task, other],
        context: context,
        now: try Fixtures.november(7, hour: 9)
    )

    #expect(result == canGo)
}
