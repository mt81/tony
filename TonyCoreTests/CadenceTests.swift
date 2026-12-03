import Foundation
import Testing
@testable import TonyCore

/// Days are days of November 2026: the 2nd is a Monday, and weeks start on Monday. Day 0 is 31 October, day 31 is 1 December.
struct CadenceCase: Sendable, CustomTestStringConvertible {
    var testDescription: String
    var cadence: Cadence?
    /// The weekdays the task allows; empty for any day.
    var days: Set<Locale.Weekday> = []
    var created = 1
    var done: [Int] = []
    /// Days with a later, a not today and a skipped completion, none of which counts as done.
    var unfinished: [Int] = []
    var on: Int
    var isDue: Bool
    var neglect = 0.0

    init(
        _ testDescription: String,
        _ cadence: Cadence?,
        days: Set<Locale.Weekday> = [],
        created: Int = 1,
        done: [Int] = [],
        unfinished: [Int] = [],
        on: Int,
        isDue: Bool,
        neglect: Double = 0
    ) {
        self.testDescription = testDescription
        self.cadence = cadence
        self.days = days
        self.created = created
        self.done = done
        self.unfinished = unfinished
        self.on = on
        self.isDue = isDue
        self.neglect = neglect
    }

    func task() throws -> TonyTask {
        TonyTask(
            id: try Fixtures.identifier(1),
            name: "Water the plants",
            icon: "leaf",
            schedule: cadence.map { .repeating($0) } ?? .once(deadline: nil),
            rank: 0,
            requirements: Requirements(weekdays: days),
            createdAt: try Fixtures.november(created)
        )
    }

    func completions() throws -> [Completion] {
        let taskID = try Fixtures.identifier(1)
        var completions: [Completion] = []
        for day in done {
            let date = try Fixtures.november(day, hour: 18)
            completions.append(Completion(id: UUID(), taskID: taskID, date: date, outcome: .done))
        }
        for day in unfinished {
            let date = try Fixtures.november(day, hour: 18)
            for outcome in [Completion.Outcome.later, .notToday, .skipped] {
                completions.append(Completion(id: UUID(), taskID: taskID, date: date, outcome: outcome))
            }
        }
        return completions
    }
}

private let everyFiveDays = Cadence.every(5, .day)
/// Tasks saved as weekdays read as every day on those days.
private let everyDay = Cadence.every(1, .day)
private let mondayAndThursday: Set<Locale.Weekday> = [.monday, .thursday]

private let cadenceCases: [CadenceCase] = [
    CadenceCase("after completion, never done, creation day", everyFiveDays, on: 1, isDue: true),
    CadenceCase("after completion, never done, 5 days in", everyFiveDays, on: 6, isDue: true, neglect: expm1(5.0 / 5)),
    CadenceCase("after completion, done, day before due", everyFiveDays, done: [2], on: 6, isDue: false),
    CadenceCase("after completion, done, due day", everyFiveDays, done: [2], on: 7, isDue: true),
    CadenceCase("after completion, done early, old due day", everyFiveDays, done: [2, 4], on: 7, isDue: false),
    CadenceCase("after completion, done early, new due day", everyFiveDays, done: [2, 4], on: 9, isDue: true),
    CadenceCase("after completion, done late, old rhythm", everyFiveDays, done: [2, 10], on: 12, isDue: false),
    CadenceCase("after completion, done late, new due day", everyFiveDays, done: [2, 10], on: 15, isDue: true),
    CadenceCase(
        "after completion, skipped",
        everyFiveDays, done: [2], unfinished: [7, 8], on: 9, isDue: true, neglect: expm1(2.0 / 5)
    ),

    CadenceCase("every 2 weeks, done, day before due", .every(2, .week), done: [2], on: 15, isDue: false),
    CadenceCase("every 2 weeks, done, due day", .every(2, .week), done: [2], on: 16, isDue: true),
    CadenceCase("every month, done, day before due", .every(1, .month), done: [3], on: 32, isDue: false),
    CadenceCase("every month, done, due day", .every(1, .month), done: [3], on: 33, isDue: true),
    CadenceCase("every month, late", .every(1, .month), done: [3], on: 43, isDue: true, neglect: expm1(10.0 / 30)),
    CadenceCase("every year, done", .every(1, .year), done: [3], on: 360, isDue: false),

    CadenceCase("migrated weekdays, never done, before first weekday", everyDay, days: mondayAndThursday, on: 1, isDue: false),
    CadenceCase("migrated weekdays, never done, first weekday", everyDay, days: mondayAndThursday, on: 2, isDue: true),
    CadenceCase("migrated weekdays, done on the day, next day", everyDay, days: mondayAndThursday, done: [2], on: 3, isDue: false),
    CadenceCase("migrated weekdays, done on the day, next weekday", everyDay, days: mondayAndThursday, done: [2], on: 5, isDue: true),
    CadenceCase("migrated weekdays, done early, still due on the day", everyDay, days: mondayAndThursday, done: [2, 4], on: 5, isDue: true),
    CadenceCase("migrated weekdays, late", everyDay, days: mondayAndThursday, on: 3, isDue: true, neglect: expm1(1.0 / 3.5)),
    CadenceCase("migrated weekdays, done late", everyDay, days: mondayAndThursday, done: [3], on: 4, isDue: false),
    CadenceCase("migrated weekdays, done late, next weekday", everyDay, days: mondayAndThursday, done: [3], on: 5, isDue: true),
    CadenceCase("migrated weekdays, skipped", everyDay, days: mondayAndThursday, unfinished: [2], on: 4, isDue: true, neglect: expm1(2.0 / 3.5)),

    CadenceCase("one-time, never done", nil, on: 20, isDue: true),
    CadenceCase("one-time, done", nil, done: [3], on: 20, isDue: false),
]

/// A fixed schedule, starting on a day of November 2026.
struct ScheduleCase: Sendable, CustomTestStringConvertible {
    var testDescription: String
    var interval: Cadence.Interval
    var start: Int
    var done: [Int]
    var on: Int
    var isDue: Bool
    var neglect: Double

    init(_ testDescription: String, _ interval: Cadence.Interval, from start: Int, done: [Int] = [], on: Int, isDue: Bool, neglect: Double = 0) {
        self.testDescription = testDescription
        self.interval = interval
        self.start = start
        self.done = done
        self.on = on
        self.isDue = isDue
        self.neglect = neglect
    }

    func cadenceCase() throws -> CadenceCase {
        let cadence = Cadence(interval: interval, countedFrom: .schedule(from: try Fixtures.november(start)))
        return CadenceCase(testDescription, cadence, done: done, on: on, isDue: isDue, neglect: neglect)
    }
}

private let twoWeeks = Cadence.Interval(count: 2, unit: .week)
private let oneMonth = Cadence.Interval(count: 1, unit: .month)

private let scheduleCases: [ScheduleCase] = [
    ScheduleCase("fixed, before the start", twoWeeks, from: 9, on: 3, isDue: false),
    ScheduleCase("fixed, start day", twoWeeks, from: 2, on: 2, isDue: true),
    ScheduleCase("fixed, done, between two times", twoWeeks, from: 2, done: [2], on: 10, isDue: false),
    ScheduleCase("fixed, done, next time", twoWeeks, from: 2, done: [2], on: 16, isDue: true),
    ScheduleCase("fixed, missed, stays due", twoWeeks, from: 2, done: [2], on: 18, isDue: true, neglect: expm1(2.0 / 14)),
    ScheduleCase("fixed, done late, keeps the rhythm", twoWeeks, from: 2, done: [2, 18], on: 29, isDue: false),
    ScheduleCase("fixed, done late, next time on the rhythm", twoWeeks, from: 2, done: [2, 18], on: 30, isDue: true),
    ScheduleCase("fixed, on the 31st, falls on the 30th in November", oneMonth, from: 0, done: [1], on: 29, isDue: false),
    ScheduleCase("fixed, on the 31st, the 30th in November", oneMonth, from: 0, done: [1], on: 30, isDue: true),
    ScheduleCase("fixed, on the 31st, back to the 31st in December", oneMonth, from: 0, done: [30], on: 60, isDue: false),
    ScheduleCase("fixed, on the 31st, the 31st in December", oneMonth, from: 0, done: [30], on: 61, isDue: true),
]

@Test(arguments: scheduleCases)
func fixedScheduleDueAndNeglect(scheduleCase: ScheduleCase) throws {
    try dueAndNeglect(cadenceCase: try scheduleCase.cadenceCase())
}

@Test(arguments: cadenceCases)
func dueAndNeglect(cadenceCase: CadenceCase) throws {
    let task = try cadenceCase.task()
    let completions = try cadenceCase.completions()
    let day = try Fixtures.november(cadenceCase.on, hour: 8)

    #expect(task.isDue(completions: completions, on: day, calendar: Fixtures.calendar) == cadenceCase.isDue)

    let neglect = task.neglect(completions: completions, on: day, calendar: Fixtures.calendar)
    #expect(abs(neglect - cadenceCase.neglect) < 1e-9)
}

@Test func sameDelayWeighsMoreOnAShortCadence() throws {
    let day = try Fixtures.november(18)
    let weekly = try CadenceCase("weekly", .every(1, .week), done: [1], on: 18, isDue: true).task()
    let monthly = try CadenceCase("monthly", .every(1, .month), on: 11, isDue: true).task()
    let doneOnTheFirst = [
        Completion(id: UUID(), taskID: weekly.id, date: try Fixtures.november(1), outcome: .done),
    ]

    let weeklyNeglect = weekly.neglect(completions: doneOnTheFirst, on: day, calendar: Fixtures.calendar)
    let monthlyNeglect = monthly.neglect(completions: [], on: try Fixtures.november(11), calendar: Fixtures.calendar)

    #expect(abs(weeklyNeglect - expm1(10.0 / 7)) < 1e-9)
    #expect(abs(monthlyNeglect - expm1(10.0 / 30)) < 1e-9)
    #expect(weeklyNeglect > monthlyNeglect)
}

@Test func stepsOtherTasksAndLaterDaysDoNotCountAsDone() throws {
    let task = try CadenceCase("task", everyFiveDays, on: 7, isDue: true).task()
    let completions = [
        Completion(id: UUID(), taskID: task.id, date: try Fixtures.november(2), outcome: .done),
        Completion(id: UUID(), taskID: task.id, stepID: try Fixtures.identifier(2), date: try Fixtures.november(6), outcome: .done),
        Completion(id: UUID(), taskID: try Fixtures.identifier(9), date: try Fixtures.november(6), outcome: .done),
        Completion(id: UUID(), taskID: task.id, date: try Fixtures.november(8), outcome: .done),
    ]

    #expect(task.isDue(completions: completions, on: try Fixtures.november(7), calendar: Fixtures.calendar))
}

@Test func dueDayIsTheNextDayTheTaskComesDue() throws {
    let task = try CadenceCase("due day", everyFiveDays, on: 3, isDue: false).task()
    let done = [Completion(id: UUID(), taskID: task.id, date: try Fixtures.november(2, hour: 18), outcome: .done)]

    #expect(task.dueDay(completions: done, on: try Fixtures.november(3), calendar: Fixtures.calendar) == (try Fixtures.november(7)))
}
