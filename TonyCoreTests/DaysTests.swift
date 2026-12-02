import Foundation
import Testing
@testable import TonyCore

// Days are days of November 2026 (see CadenceCase): the 2nd is a Monday, the 1st a Sunday, the 31st is 1 December (a Tuesday).

private let mondays: Set<Locale.Weekday> = [.monday]
private let mondayAndThursday: Set<Locale.Weekday> = [.monday, .thursday]
private let everyWeekday: Set<Locale.Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday]

private func fixed(_ count: Int, _ unit: Cadence.Interval.Unit, from start: Int) -> Cadence {
    Cadence(interval: Cadence.Interval(count: count, unit: unit), countedFrom: .schedule(from: Fixtures.date(november: start)))
}

// MARK: A repeating task's due day moves to the next allowed day

private func movedCases() -> [CadenceCase] {
    [
        // Every 5 days, done on Monday 2: due on Saturday 7, moved to Monday 9.
        CadenceCase("days, every 5 days, before the moved day", .every(5, .day), days: mondayAndThursday, done: [2], on: 8, isDue: false),
        CadenceCase("days, every 5 days, the due day is not allowed", .every(5, .day), days: mondayAndThursday, done: [2], on: 7, isDue: false),
        CadenceCase("days, every 5 days, the moved day", .every(5, .day), days: mondayAndThursday, done: [2], on: 9, isDue: true),
        // Done on Wednesday 4: due on Monday 9, which is allowed.
        CadenceCase("days, every 5 days, the due day is allowed, before it", .every(5, .day), days: mondayAndThursday, done: [4], on: 8, isDue: false),
        CadenceCase("days, every 5 days, the due day is allowed, on it", .every(5, .day), days: mondayAndThursday, done: [4], on: 9, isDue: true),
        // Every week on Tuesdays, done on Wednesday 4: due on Wednesday 11, moved to Tuesday 17.
        CadenceCase("days, every week, before the moved day", .every(1, .week), days: [.tuesday], done: [4], on: 16, isDue: false),
        CadenceCase("days, every week, the moved day", .every(1, .week), days: [.tuesday], done: [4], on: 17, isDue: true),
        CadenceCase("days, every week, the due day is allowed", .every(1, .week), days: [.tuesday], done: [3], on: 10, isDue: true),
        // Every month, done on Tuesday 3: due on Thursday 3 December (day 33), moved to Friday 4 December.
        CadenceCase("days, every month, the due day is not allowed", .every(1, .month), days: [.friday], done: [3], on: 33, isDue: false),
        CadenceCase("days, every month, the moved day", .every(1, .month), days: [.friday], done: [3], on: 34, isDue: true),
        // Fixed schedule every 2 weeks from Monday 2, on Wednesdays.
        CadenceCase("days, fixed, never done, before the moved start", fixed(2, .week, from: 2), days: [.wednesday], on: 3, isDue: false),
        CadenceCase("days, fixed, never done, the moved start", fixed(2, .week, from: 2), days: [.wednesday], on: 4, isDue: true),
        CadenceCase("days, fixed, done, before the moved time", fixed(2, .week, from: 2), days: [.wednesday], done: [4], on: 17, isDue: false),
        CadenceCase("days, fixed, done, the moved time", fixed(2, .week, from: 2), days: [.wednesday], done: [4], on: 18, isDue: true),
        CadenceCase("days, fixed, a month, moved to a Friday", fixed(1, .month, from: 3), days: [.friday], done: [3], on: 33, isDue: false),
        CadenceCase("days, fixed, a month, the moved Friday", fixed(1, .month, from: 3), days: [.friday], done: [3], on: 34, isDue: true),
        // All the days on is the same as no days.
        CadenceCase("days, all on, due day", .every(5, .day), days: everyWeekday, done: [2], on: 7, isDue: true),
        CadenceCase("days, all on, day before", .every(5, .day), days: everyWeekday, done: [2], on: 6, isDue: false),
    ]
}

// MARK: Once missed, due on any day until done

private func missedCases() -> [CadenceCase] {
    [
        // Due on Monday 9 (moved from Saturday 7); not done.
        CadenceCase("missed, the day after, not allowed", .every(5, .day), days: mondays, done: [2], on: 10, isDue: true, neglect: expm1(1.0 / 7)),
        CadenceCase("missed, days after, not allowed", .every(5, .day), days: mondays, done: [2], on: 13, isDue: true, neglect: expm1(4.0 / 7)),
        // Done late on Tuesday 10: the rhythm restarts from the day it was done: due 15, a Sunday, moved to Monday 16.
        CadenceCase("missed, done on a day not allowed, not due again at once", .every(5, .day), days: mondays, done: [2, 10], on: 11, isDue: false),
        CadenceCase("missed, done on a day not allowed, the next due day is moved", .every(5, .day), days: mondays, done: [2, 10], on: 15, isDue: false),
        CadenceCase("missed, done on a day not allowed, the next moved day", .every(5, .day), days: mondays, done: [2, 10], on: 16, isDue: true),
        CadenceCase("missed, skipped, still due on any day", .every(1, .week), days: mondays, done: [2], unfinished: [9, 10], on: 11, isDue: true, neglect: expm1(2.0 / 7)),
    ]
}

@Test(arguments: movedCases() + missedCases())
func aRepeatingTasksDueDayMovesToTheNextAllowedDay(cadenceCase: CadenceCase) throws {
    try dueAndNeglect(cadenceCase: cadenceCase)
}

@Test func theDueDayIsTheMovedDay() throws {
    let task = try CadenceCase("moved", .every(5, .day), days: mondays, done: [2], on: 3, isDue: false).task()
    let done = [Completion(id: UUID(), taskID: task.id, date: try Fixtures.november(2, hour: 18), outcome: .done)]

    #expect(task.dueDay(completions: done, on: try Fixtures.november(3), calendar: Fixtures.calendar) == (try Fixtures.november(9)))
}

// MARK: Neglect: the period is the longer of the interval and 7 / allowed days

private func neglectCases() -> [CadenceCase] {
    [
        // The created day, Sunday 1, is allowed by no one: due on Monday 2 at the earliest. Overdue days count from the moved day.
        CadenceCase("neglect, days longer than the interval", .every(1, .day), days: mondays, created: 2, on: 9, isDue: true, neglect: expm1(7.0 / 7)),
        CadenceCase("neglect, interval longer than the days", .every(5, .day), days: mondayAndThursday, created: 2, on: 7, isDue: true, neglect: expm1(5.0 / 5)),
        CadenceCase("neglect, three days a week, interval of a day", .every(1, .day), days: [.monday, .wednesday, .friday], created: 2, on: 4, isDue: true, neglect: expm1(2.0 / (7.0 / 3))),
        CadenceCase("neglect, a longer interval wins over one day", .every(2, .week), days: mondays, done: [2], on: 20, isDue: true, neglect: expm1(4.0 / 14)),
        // Done on Monday 2: due on Wednesday 2 December, moved to Monday 7 December (day 37).
        CadenceCase("neglect, a month is 30 days", .every(1, .month), days: mondays, done: [2], on: 40, isDue: true, neglect: expm1(3.0 / 30)),
        CadenceCase("neglect, all days on, the interval only", .every(2, .day), days: everyWeekday, created: 2, on: 6, isDue: true, neglect: expm1(4.0 / 2)),
        CadenceCase("neglect, not overdue on the moved day", .every(1, .day), days: mondays, created: 2, on: 2, isDue: true, neglect: 0),
        CadenceCase("neglect, not yet due", .every(5, .day), days: mondays, done: [2], on: 8, isDue: false, neglect: 0),
    ]
}

@Test(arguments: neglectCases())
func neglectUsesTheLongerOfTheIntervalAndSevenOverTheAllowedDays(cadenceCase: CadenceCase) throws {
    try dueAndNeglect(cadenceCase: cadenceCase)
}

// MARK: A one-time task with a deadline and no allowed day left before it

/// A one-time task created on Monday 2 November, by Friday 6 November unless told otherwise.
private func oneTime(days: Set<Locale.Weekday>, deadline: Int? = 6) throws -> TonyTask {
    TonyTask(
        id: try Fixtures.identifier(1),
        name: "Passport",
        icon: "doc",
        schedule: .once(deadline: try deadline.map { try Fixtures.november($0) }),
        rank: 0,
        requirements: Requirements(weekdays: days),
        createdAt: try Fixtures.november(2)
    )
}

struct DeadlineCase: Sendable, CustomTestStringConvertible {
    var testDescription: String
    var days: Set<Locale.Weekday>
    var done: [Int] = []
    var on: Int
    var isDue: Bool

    init(_ testDescription: String, days: Set<Locale.Weekday>, done: [Int] = [], on: Int, isDue: Bool) {
        self.testDescription = testDescription
        self.days = days
        self.done = done
        self.on = on
        self.isDue = isDue
    }
}

// The week of the deadline: Monday 2 to Sunday 8, the deadline on Friday 6.
private let deadlineCases: [DeadlineCase] = [
    DeadlineCase("an allowed day is left, before it", days: [.thursday, .saturday], on: 3, isDue: false),
    DeadlineCase("an allowed day is left, the day before it", days: [.thursday, .saturday], on: 4, isDue: false),
    DeadlineCase("an allowed day is left, on it", days: [.thursday, .saturday], on: 5, isDue: true),
    DeadlineCase("the deadline day is the allowed day, before it", days: [.friday], on: 3, isDue: false),
    DeadlineCase("the only allowed day is after the deadline, the day it is created", days: [.saturday], on: 2, isDue: true),
    DeadlineCase("the only allowed day is after the deadline, later", days: [.saturday], on: 4, isDue: true),
    DeadlineCase("the only allowed day is after the deadline, on the deadline", days: [.saturday], on: 6, isDue: true),
    DeadlineCase("the last allowed day passed, until the deadline", days: [.tuesday, .saturday], on: 5, isDue: true),
    DeadlineCase("the deadline day is the allowed day, on it", days: [.friday], on: 6, isDue: true),
    DeadlineCase("no allowed day left, done", days: [.saturday], done: [3], on: 4, isDue: false),
]

@Test(arguments: deadlineCases)
func aOneTimeTaskWithNoAllowedDayLeftBeforeItsDeadlineMayBePlannedAnyDay(deadlineCase: DeadlineCase) throws {
    let task = try oneTime(days: deadlineCase.days)
    let completions = try deadlineCase.done.map { day in
        Completion(id: UUID(), taskID: task.id, date: try Fixtures.november(day, hour: 18), outcome: .done)
    }

    #expect(task.isDue(completions: completions, on: try Fixtures.november(deadlineCase.on, hour: 8), calendar: Fixtures.calendar) == deadlineCase.isDue)
}


// MARK: A one-time task without a deadline

/// Created on Monday 2 November.
private let oneTimeCases: [DeadlineCase] = [
    DeadlineCase("no days, the day it is created", days: [], on: 2, isDue: true),
    DeadlineCase("before the allowed day", days: [.wednesday], on: 3, isDue: false),
    DeadlineCase("the allowed day", days: [.wednesday], on: 4, isDue: true),
    DeadlineCase("the allowed day is the day it is created", days: [.monday], on: 2, isDue: true),
    DeadlineCase("the allowed day passed, any day", days: [.wednesday], on: 5, isDue: true),
    DeadlineCase("the allowed day passed, long after", days: [.wednesday], on: 20, isDue: true),
    DeadlineCase("done on the allowed day", days: [.wednesday], done: [4], on: 5, isDue: false),
    DeadlineCase("done before the allowed day", days: [.wednesday], done: [3], on: 4, isDue: false),
]

@Test(arguments: oneTimeCases)
func aOneTimeTasksDueDayMovesToTheNextAllowedDayAndOnceMissedAnyDayUntilDone(oneTimeCase: DeadlineCase) throws {
    let task = try oneTime(days: oneTimeCase.days, deadline: nil)
    let completions = try oneTimeCase.done.map { day in
        Completion(id: UUID(), taskID: task.id, date: try Fixtures.november(day, hour: 18), outcome: .done)
    }

    #expect(task.isDue(completions: completions, on: try Fixtures.november(oneTimeCase.on, hour: 8), calendar: Fixtures.calendar) == oneTimeCase.isDue)
}
