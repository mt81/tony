import Foundation
import Testing
@testable import TonyCore

// How the sets spread over the days. Days are days of November 2026: the 6th is a Friday worked at home, the 7th a free Saturday.

private func sixTasks(rank: Int = 0) throws -> [TonyTask] {
    try (1...6).map { try Fixtures.task($0, "Task \($0)", rank: $0) }
}

/// How many sets start on the day.
private func setCount(_ list: [SchedulerTask], on day: Int) throws -> Int {
    try list.filter { $0.day == (try Fixtures.november(day)) }.count
}

// MARK: Selection over the week

@Test func aHeavyDayOfMeetingsSlidesATaskToTheNextDay() throws {
    // Sheet row 98
    let vacuum = try Fixtures.task(1, "Vacuum")
    var heavy = try SchedulerScene([vacuum], day: 6)
    heavy.busyIntervals = try Fixtures.meetingsAllDay(6)
    heavy.configuration = try Fixtures.drainingConfiguration()

    #expect(try SchedulerScene([vacuum], day: 6).schedule().map(\.day) == [try Fixtures.november(6)])
    #expect(try heavy.schedule().map(\.day) == [try Fixtures.november(7)])
}

@Test func aTaskWithAnEndDateOnADayOverBudgetIsNeverDropped() throws {
    // Sheet row 100
    let dueFriday = try Fixtures.task(1, "Tax return", cadence: nil, mustHappenBy: try Fixtures.november(6, hour: 20))
    let dueSaturday = try Fixtures.task(2, "Passport", cadence: nil, mustHappenBy: try Fixtures.november(7, hour: 20))
    var scene = try SchedulerScene([dueFriday, dueSaturday], day: 6)
    scene.busyIntervals = try Fixtures.meetingsAllDay(6)
    scene.configuration = try Fixtures.drainingConfiguration()

    let list = try scene.schedule()

    #expect(list.set(of: dueFriday.id).map(\.day) == [try Fixtures.november(6)])
    #expect(list.set(of: dueSaturday.id).map(\.day) == [try Fixtures.november(7)])
}

@Test func theBudgetLimitsTheDayAndTheOtherTasksGoLater() throws {
    // Sheet row 101
    let tasks = try (1...6).map { try Fixtures.moderateTask($0, rank: $0) }
    var scene = try SchedulerScene(tasks)
    scene.takeWeekOff()
    scene.configuration = try Fixtures.drainingConfiguration()

    let list = try scene.schedule()
    let saturday = try setCount(list, on: 7)

    #expect(list.count == 6)
    #expect((1..<6).contains(saturday))
    #expect(try list.filter { $0.day > (try Fixtures.november(7)) }.count == 6 - saturday)
}

@Test func aHigherChargeFloorPlacesFewerTasksOnTheDay() throws {
    // Sheet row 102
    var usual = try SchedulerScene(try (1...6).map { try Fixtures.moderateTask($0, rank: $0) })
    usual.takeWeekOff()
    usual.configuration = try Fixtures.drainingConfiguration()
    var fewer = usual
    fewer.configuration.energy.minimumChargePercent = 50

    let (a, b) = (try setCount(try fewer.schedule(), on: 7), try setCount(try usual.schedule(), on: 7))
    #expect(a < b, "\(a) \(b)")
}

@Test func aDailyTaskOverTheDaysShownAppearsOnceAsItsOneSet() throws {
    // Sheet row 103
    let supplements = try Fixtures.task(1, "Supplements", cadence: .every(1, .day))

    let list = try SchedulerScene([supplements]).schedule()

    #expect(list.count == 1)
    #expect(list.set(of: supplements.id).count == 1)
}

@Test func aTaskAllowedOnSomeWeekdaysOnlyAndNeverDoneIsPlacedOnItsFirstAllowedDayOnly() throws {
    // Sheet row 104
    let gym = try Fixtures.task(1, "Gym", cadence: .every(1, .day), requirements: Requirements(weekdays: [.monday, .wednesday, .friday]))

    let list = try SchedulerScene([gym]).schedule()

    // Saturday 7 is not allowed: Monday 9 is the first day.
    #expect(list.map(\.day) == [try Fixtures.november(9)])
}

@Test func aTaskEveryTwoDaysNeverDoneIsPlacedOnceOnItsFirstDay() throws {
    // Sheet row 105
    var task = try Fixtures.task(1, "Gym", cadence: .every(2, .day))
    task.createdAt = try Fixtures.november(7)

    let list = try SchedulerScene([task]).schedule()

    #expect(list.map(\.day) == [try Fixtures.november(9)])
}

@Test func theSchedulersDaysSavedAndReadBackAreTheSame() throws {
    // Sheet row 108
    let scene = try SchedulerScene(try sixTasks())
    let list = try scene.schedule()
    let days = WeekPlan(days: Scheduler.days(of: list, input: try scene.input()).days)

    #expect(!days.days.isEmpty)
    #expect(try JSONDecoder().decode(WeekPlan.self, from: JSONEncoder().encode(days)) == days)
}

@Test func aLargerEveningReservePlacesFewerTasksOnTheDay() throws {
    // Sheet row 109
    var usual = try SchedulerScene(try (1...6).map { try Fixtures.moderateTask($0, rank: $0) })
    usual.takeWeekOff()
    usual.configuration = try Fixtures.drainingConfiguration()
    usual.configuration.energy.minimumBedtimeChargePercent = 0
    var reserved = usual
    reserved.configuration.energy.minimumBedtimeChargePercent = 50

    let (a, b) = (try setCount(try reserved.schedule(), on: 7), try setCount(try usual.schedule(), on: 7))
    #expect(a < b, "\(a) \(b)")
}

@Test(.tags(.toVerify)) func aTaskWithAnEndDateIsPlacedBeforeATaskWithAHigherScore() throws {
    // Sheet row 110
    let vacuum = try Fixtures.task(1, "Vacuum", rank: 0)
    let passport = try Fixtures.task(2, "Passport", rank: 5, cadence: nil, mustHappenBy: try Fixtures.november(9))
    var scene = try SchedulerScene([vacuum, passport])
    scene.takeWeekOff()

    let list = try scene.schedule()
    let first = try #require(list.set(of: passport.id).first)
    let second = try #require(list.set(of: vacuum.id).first)

    #expect(try first.isAt(7, hour: 7))
    #expect(second.scheduledAt >= first.interval.end)
}

// MARK: Sliding to the next day

@Test func aTaskThatDoesNotFitFridayGoesToSaturdayEvenWhenSundayIsLighter() throws {
    // Sheet row 111
    let vacuum = try Fixtures.task(1, "Vacuum")
    var scene = try SchedulerScene([vacuum], day: 6)
    // A heavy Friday, a Saturday with a morning of meetings, then a free Sunday, the lightest.
    scene.busyIntervals = try Fixtures.meetingsAllDay(6) + (9..<13).map { DateInterval(start: try Fixtures.november(7, hour: $0), duration: 3600) }
    scene.configuration = try Fixtures.drainingConfiguration()

    #expect(try scene.schedule().map(\.day) == [try Fixtures.november(7)])
}

@Test func aTaskSlidFromFridayGoesFirstOnSaturdayAndPushesTheOthersOn() async throws {
    // Sheet row 112
    let slid = try Fixtures.task(1, "Slid", rank: 0, cadence: .every(1, .day))
    var saturdays = try Fixtures.task(2, "Saturday", rank: 1, cadence: .every(1, .day))
    saturdays.createdAt = try Fixtures.november(6)
    let setup = try Setup(routine: Fixtures.routine(), day: 6, tasks: [slid, saturdays])
    await setup.coordinator.start()
    let friday = try #require(try await setup.undone(of: slid.id).first)

    try await setup.coordinator.record(.notToday, on: friday.planItem)

    let kept = await setup.kept()
    let first = try #require(kept.first { $0.taskID == slid.id })
    let pushed = try #require(kept.first { $0.taskID == saturdays.id })
    #expect(try first.isAt(7, hour: 7))
    #expect(pushed.scheduledAt >= first.interval.end)
}

@Test func aTaskWithAnEndDateThatSlidesNeverGoesPastItsEnd() async throws {
    // Sheet row 113
    let end = try Fixtures.november(8, hour: 20)
    let task = try Fixtures.task(1, "Passport", cadence: nil, mustHappenBy: end)
    let sunday = CalendarEvent(interval: try Fixtures.busyDay(8))
    let setup = try Setup(tasks: [task], events: [sunday])
    await setup.coordinator.start()
    let planned = try #require(try await setup.undone(of: task.id).first)

    try await setup.coordinator.record(.notToday, on: planned.planItem)

    let kept = await setup.kept()
    let moved = try #require(kept.first)
    withKnownIssue("Not today looks for a day past the end date when the days up to it are full") {
        #expect(moved.scheduledAt <= end)
    }
}

@Test(.tags(.toVerify)) func notTodayWithNoLaterDayInSevenThatFitsPlacesTheTaskFurtherAheadUpToTheCap() async throws {
    // Sheet row 114
    let chore = try Fixtures.task(1, "Chore")
    let nextSevenDays = CalendarEvent(interval: DateInterval(start: try Fixtures.november(8), end: try Fixtures.november(15)))
    let setup = try Setup(tasks: [chore], events: [nextSevenDays])
    await setup.coordinator.start()
    let planned = try #require(try await setup.undone(of: chore.id).first)

    try await setup.coordinator.record(.notToday, on: planned.planItem)

    #expect(try #require(await setup.kept().first).day == (try Fixtures.november(15)))
}
