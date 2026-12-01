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
