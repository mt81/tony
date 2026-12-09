import Foundation
import Testing
@testable import TonyCore

// How the sets spread over the days. Days are days of November 2026: the 6th is a Friday worked at home, the 7th a free Saturday.

/// How many sets start on the day.
private func setCount(_ list: [SchedulerTask], on day: Int) throws -> Int {
    try list.filter { $0.day == (try Fixtures.november(day)) }.count
}

// MARK: Selection over the week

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

enum TighterBudget: CaseIterable, CustomTestStringConvertible {
    case higherChargeFloor
    case largerEveningReserve

    var testDescription: String { "\(self)" }

    func tighten(_ configuration: inout SchedulerConfiguration) {
        switch self {
        case .higherChargeFloor: configuration.energy.minimumChargePercent = 50
        case .largerEveningReserve: configuration.energy.minimumBedtimeChargePercent = 50
        }
    }
}

@Test(arguments: TighterBudget.allCases)
func aTighterBudgetPlacesFewerTasksOnTheDay(budget: TighterBudget) throws {
    // Sheet row 101
    var usual = try SchedulerScene(try (1...6).map { try Fixtures.moderateTask($0, rank: $0) })
    usual.takeWeekOff()
    usual.configuration = try Fixtures.drainingConfiguration()
    usual.configuration.energy.minimumBedtimeChargePercent = 0
    var tighter = usual
    budget.tighten(&tighter.configuration)

    let (fewer, usually) = (try setCount(try tighter.schedule(), on: 7), try setCount(try usual.schedule(), on: 7))
    #expect(fewer < usually, "\(fewer) \(usually)")
}

@Test func aTaskAllowedOnSomeWeekdaysOnlyAndNeverDoneIsPlacedOnItsFirstAllowedDayOnly() throws {
    // Sheet row 104
    let gym = try Fixtures.task(1, "Gym", cadence: .every(1, .day), requirements: Requirements(weekdays: [.monday, .wednesday, .friday]))

    let list = try SchedulerScene([gym]).schedule()

    // Saturday 7 is not allowed: Monday 9 is the first day.
    #expect(list.map(\.day) == [try Fixtures.november(9)])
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
    #expect(moved.scheduledAt <= end)
}

@Test func notTodayWithNoneOfTheNextSevenDaysFittingGoesOnTheFirstDayThatFits() async throws {
    // Sheet row 114
    let chore = try Fixtures.task(1, "Chore")
    let busyUntilDay12 = CalendarEvent(interval: DateInterval(start: try Fixtures.november(8), end: try Fixtures.november(19)))
    let setup = try Setup(tasks: [chore], events: [busyUntilDay12])
    await setup.coordinator.start()
    let planned = try #require(try await setup.undone(of: chore.id).first)

    try await setup.coordinator.record(.notToday, on: planned.planItem)

    #expect(try #require(await setup.kept().first).day == (try Fixtures.november(19)))
}
