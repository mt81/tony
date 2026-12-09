import Foundation
import Testing
@testable import TonyCore

// Days are days of November 2026: the 2nd is a Monday, the 7th a Saturday, free all day at home.
// A scene starts on Saturday 7 at 7:00 unless told otherwise.

// MARK: Tasks already scheduled

@Test func aSetStartedEarlierKeepsItsUndoneTaskWhereItIsAndIsNotScheduledAgain() throws {
    // Sheet row 8
    let laundry = try Fixtures.laundry()
    let set = try #require(laundry.schedulerSet(setID: UUID(), scheduledAt: try Fixtures.november(2, hour: 17)))
    let fold = set.chain[2].alone
    let monday = try Fixtures.november(2, hour: 12)
    let done = set.chain.dropLast().map { Fixtures.done(taskID: laundry.id, at: monday, subtaskID: $0.subtaskID, setID: fold.setID) }
    var scene = try SchedulerScene([laundry], day: 4)
    scene.list = [fold]
    scene.log = Array(done)

    #expect(try scene.schedule() == [fold])
}

@Test func aTaskScheduledTwoDaysAgoAndNeverDoneStaysAtItsTime() throws {
    // Sheet row 9
    let task = try Fixtures.task(1, "Plants")
    let missed = try #require(task.schedulerSet(setID: UUID(), scheduledAt: try Fixtures.november(5, hour: 10)))
    var scene = try SchedulerScene([task])
    scene.list = [missed]

    #expect(try scene.schedule() == [missed])
}

// MARK: New sets

@Test func aNewSetIsPlacedOnOneDayInOrderEachAfterTheOneBeforeAndItsWait() throws {
    // Sheet row 10
    let laundry = try Fixtures.dueLaundry()

    let set = try SchedulerScene([laundry]).schedule().set(of: laundry.id)

    #expect(set.count == 3)
    #expect(Set(set.map(\.day)).count == 1)
    for (earlier, later) in zip(set, set.dropFirst()) {
        #expect(later.scheduledAt >= earlier.interval.end.addingTimeInterval(earlier.minimumGapToNextStep))
    }
}

enum NoRoomToday: CaseIterable, CustomTestStringConvertible {
    case requirements
    case freeTime
    case energy

    var testDescription: String { "\(self)" }

    /// The scene, and the day the set must go to instead of today.
    func scene(for task: TonyTask) throws -> (scene: SchedulerScene, day: Int) {
        switch self {
        case .requirements:
            // Tuesday 3 is an office day; the task needs home, the next home day is Friday 6.
            var scene = try SchedulerScene([task], day: 3)
            scene.tasks[0].requirements = Requirements(location: .home)
            return (scene, 6)
        case .freeTime:
            var scene = try SchedulerScene([task])
            scene.busyIntervals = [try Fixtures.busyDay(7)]
            return (scene, 8)
        case .energy:
            var scene = try SchedulerScene([task], day: 6)
            scene.busyIntervals = try Fixtures.meetingsAllDay(6)
            scene.configuration = try Fixtures.drainingConfiguration()
            return (scene, 7)
        }
    }
}

@Test(arguments: NoRoomToday.allCases)
func aNewSetThatDoesNotFitTodayGoesWholeToTheNextDayThatFits(reason: NoRoomToday) throws {
    // Sheet row 11
    let laundry = try Fixtures.dueLaundry()
    let (scene, day) = try reason.scene(for: laundry)

    let set = try scene.schedule().set(of: laundry.id)

    #expect(set.count == 3)
    #expect(try set.allSatisfy { $0.day == (try Fixtures.november(day)) })
}

@Test func aNewSetThatFitsNoDayInSevenButFitsDayTwelveIsPlacedThere() throws {
    // Sheet row 12
    let task = try Fixtures.task(1, "Plants", cadence: .every(1, .day))
    var scene = try SchedulerScene([task])
    // Saturday 7 is day 0: days 0 to 11 are taken, Thursday 19 is day 12.
    scene.busyIntervals = try (7..<19).map { try Fixtures.busyDay($0) }

    let set = try scene.schedule().set(of: task.id)

    #expect(set.map(\.day) == [try Fixtures.november(19)])
}

enum FitsNowhere: CaseIterable, CustomTestStringConvertible {
    case requirements
    case budget

    var testDescription: String { "\(self)" }

    func scene(for task: TonyTask) throws -> SchedulerScene {
        var scene = try SchedulerScene([task])
        scene.dayCount = 3
        scene.configuration.searchDays = 3
        switch self {
        case .requirements:
            // Saturday, Sunday and Monday are all at home.
            scene.tasks[0].requirements = Requirements(location: .office)
        case .budget:
            scene.configuration.energy.minimumChargePercent = 101
        }
        return scene
    }
}

@Test(arguments: FitsNowhere.allCases)
func aNewSetThatFitsNoDayUpToTheCapIsPlacedOnItsDueDayWhateverItNeeds(reason: FitsNowhere) throws {
    // Sheet row 13
    let task = try Fixtures.task(1, "Plants", cadence: .every(1, .day))

    let set = try reason.scene(for: task).schedule().set(of: task.id)

    // Due since Monday 2 November: today, the first day searched.
    #expect(set.map(\.day) == [try Fixtures.november(7)])
}

// MARK: Tasks at a set time

@Test func aTaskAtASetTimeIsPlacedThereOnAMeeting() throws {
    // Sheet row 14
    let at = try Fixtures.november(9, hour: 10)
    let task = try Fixtures.taskAt(1, "Dentist", at: at)
    var scene = try SchedulerScene([task])
    scene.busyIntervals = [DateInterval(start: try Fixtures.november(9, hour: 9, minute: 30), end: try Fixtures.november(9, hour: 10, minute: 30))]

    #expect(try scene.schedule().set(of: task.id).map(\.scheduledAt) == [at])
}

@Test func aTaskAtASetTimeIsPlacedThereOverTheBudget() throws {
    // Sheet row 15
    let at = try Fixtures.november(9, hour: 10)
    let task = try Fixtures.taskAt(1, "Dentist", at: at)
    var scene = try SchedulerScene([task])
    scene.configuration.energy.minimumChargePercent = 101

    #expect(try scene.schedule().set(of: task.id).map(\.scheduledAt) == [at])
}

@Test func aMeetingAddedOnATaskAtASetTimeDoesNotMoveIt() throws {
    // Sheet row 16
    let at = try Fixtures.november(9, hour: 10)
    let task = try Fixtures.taskAt(1, "Dentist", at: at)
    let placed = try #require(task.schedulerSet(setID: UUID(), scheduledAt: at))
    var scene = try SchedulerScene([task])
    scene.list = [placed]
    scene.busyIntervals = [DateInterval(start: try Fixtures.november(9, hour: 9, minute: 30), end: try Fixtures.november(9, hour: 10, minute: 30))]

    #expect(try scene.schedule() == [placed])
}

// MARK: Start and end dates

@Test func aTaskWithAStartDateIsNotPlacedBeforeIt() throws {
    // Sheet row 17
    var task = try Fixtures.task(1, "Passport", cadence: nil)
    let start = try Fixtures.november(10)
    task.schedule = .onceBetween(start: start, end: nil)

    let set = try SchedulerScene([task]).schedule().set(of: task.id)

    #expect(set.map(\.scheduledAt).allSatisfy { $0 >= start })
}

struct EndDateCase: Sendable, CustomTestStringConvertible {
    var testDescription: String
    /// The days that are over budget; the end date is the end of the day after the first one.
    var heavyDays: [Int]
    var end: Int
    var expectedDay: Int
}

private let endDateCases = [
    EndDateCase(testDescription: "a day before the end is free", heavyDays: [7], end: 9, expectedDay: 8),
    EndDateCase(testDescription: "every day up to the end is over budget", heavyDays: [7, 8], end: 8, expectedDay: 8)
]

@Test(arguments: endDateCases)
func aTaskWithAnEndDateOverBudgetGoesBeforeTheEndIfPossibleElseOnTheEndDay(endDateCase: EndDateCase) throws {
    // Sheet row 18
    var task = try Fixtures.task(1, "Tax return", cadence: nil)
    task.schedule = .onceBetween(start: nil, end: try Fixtures.november(endDateCase.end, hour: 20))
    var scene = try SchedulerScene([task])
    scene.busyIntervals = try endDateCase.heavyDays.flatMap { try Fixtures.meetingsAllDay($0) }
    scene.configuration = try Fixtures.drainingConfiguration()

    let set = try scene.schedule().set(of: task.id)

    #expect(set.map(\.day) == [try Fixtures.november(endDateCase.expectedDay)])
}

enum FitsNoDayBeforeTheEnd: CaseIterable, CustomTestStringConvertible {
    case requirements
    case budget

    var testDescription: String { "\(self)" }
}

@Test(arguments: FitsNoDayBeforeTheEnd.allCases)
func aTaskWithAnEndDateThatFitsNoDayBeforeItsEndGoesOnItsLastDayWhateverItNeeds(reason: FitsNoDayBeforeTheEnd) throws {
    // Sheet row 19
    var task = try Fixtures.task(1, "Tax return", cadence: nil)
    task.schedule = .onceBetween(start: nil, end: try Fixtures.november(8, hour: 20))
    var scene = try SchedulerScene([task])
    switch reason {
    case .requirements: scene.tasks[0].requirements = Requirements(location: .office)
    case .budget: scene.configuration.energy.minimumChargePercent = 101
    }

    let set = try scene.schedule().set(of: task.id)

    #expect(set.map(\.day) == [try Fixtures.november(8)])
}

// MARK: Meetings

@Test func aMeetingAddedTomorrowOverAScheduledSubtaskMovesItToTheNextFreeTime() throws {
    // Sheet row 24
    let task = try Fixtures.task(1, "Plants")
    let placed = try #require(task.schedulerSet(setID: UUID(), scheduledAt: try Fixtures.november(8, hour: 10)))
    var scene = try SchedulerScene([task])
    scene.list = [placed]
    scene.busyIntervals = [DateInterval(start: try Fixtures.november(8, hour: 9, minute: 30), end: try Fixtures.november(8, hour: 11))]

    let moved = try #require(try scene.schedule().first)

    #expect(try moved.isAt(8, hour: 11))
}

@Test func aMeetingAddedYesterdayOverASubtaskScheduledThenMovesNothing() throws {
    // Sheet row 25
    let task = try Fixtures.task(1, "Plants")
    let placed = try #require(task.schedulerSet(setID: UUID(), scheduledAt: try Fixtures.november(6, hour: 10)))
    var scene = try SchedulerScene([task], hour: 12)
    scene.list = [placed]
    scene.busyIntervals = [DateInterval(start: try Fixtures.november(6, hour: 9, minute: 30), end: try Fixtures.november(6, hour: 11))]

    #expect(try scene.schedule() == [placed])
}

// MARK: Day modes

@Test func skipOnASaturdayAfterTodayKeepsOnlyTheTasksWithAnEndDate() throws {
    // Sheet row 29
    let plain = try Fixtures.task(1, "Plants")
    let deadline = try Fixtures.task(2, "Tax return", cadence: nil, mustHappenBy: try Fixtures.november(7, hour: 20))
    let saturday = try Fixtures.november(7, hour: 10)
    var scene = try SchedulerScene([plain, deadline], day: 5)
    scene.list = [
        try #require(plain.schedulerSet(setID: UUID(), scheduledAt: saturday)),
        try #require(deadline.schedulerSet(setID: UUID(), scheduledAt: saturday))
    ]
    scene.modes = [try Fixtures.november(7): .skip]

    let result = try scene.schedule()

    #expect(result.set(of: plain.id).map(\.day) == [try Fixtures.november(8)])
    #expect(result.set(of: deadline.id).map(\.scheduledAt) == [saturday])
}

@Test func aDayModeTurnedOffPlacesNothingBackOnThatDay() throws {
    // Sheet row 30
    let plain = try Fixtures.task(1, "Plants")
    let saturday = try Fixtures.november(7, hour: 10)
    var scene = try SchedulerScene([plain], day: 5)
    scene.list = [try #require(plain.schedulerSet(setID: UUID(), scheduledAt: saturday))]
    scene.modes = [try Fixtures.november(7): .skip]
    scene.list = try scene.schedule()

    scene.modes = [:]
    let result = try scene.schedule()

    #expect(result == scene.list)
    #expect(result.set(of: plain.id).map(\.day) == [try Fixtures.november(8)])
}

// MARK: The days shown

@Test func theDaysRunFromTheEarliestUndoneTaskToTheLastAndPastDaysShowTheirDoneTasks() throws {
    // Sheet row 31
    let task = try Fixtures.task(1, "Plants")
    let missed = try #require(task.schedulerSet(setID: UUID(), scheduledAt: try Fixtures.november(5, hour: 10)))
    let planned = try #require(try Fixtures.task(2, "Vacuum").schedulerSet(setID: UUID(), scheduledAt: try Fixtures.november(9, hour: 10)))
    let done = Fixtures.done(taskID: UUID(), at: try Fixtures.november(5, hour: 18))
    var scene = try SchedulerScene([task])
    scene.list = [missed, planned]
    let doneToday = Fixtures.done(taskID: UUID(), at: scene.now)
    scene.log = [done, doneToday]

    let days = Scheduler.days(of: scene.list, input: try scene.input()).days
    let thursday = try #require(days.first)
    let today = try #require(days.first { $0.date == (try? Fixtures.november(7)) })

    #expect(days.map(\.date) == (try (5...9).map { try Fixtures.november($0) }))
    #expect(thursday.plan.items.filter(\.isDone).map(\.schedulerTaskID) == [done.id])
    #expect(today.plan.items.filter(\.isDone).map(\.schedulerTaskID) == [doneToday.id])
    #expect(thursday.plan.undone.map(\.schedulerTaskID) == [missed.id])
}
