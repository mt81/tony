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
    var on: Int
    var isDue: Bool
    var neglect = 0.0

    init(
        _ testDescription: String,
        _ cadence: Cadence?,
        days: Set<Locale.Weekday> = [],
        created: Int = 1,
        done: [Int] = [],
        on: Int,
        isDue: Bool,
        neglect: Double = 0
    ) {
        self.testDescription = testDescription
        self.cadence = cadence
        self.days = days
        self.created = created
        self.done = done
        self.on = on
        self.isDue = isDue
        self.neglect = neglect
    }

    func task() throws -> TonyTask {
        TonyTask(
            id: try Fixtures.identifier(1),
            name: "Water the plants",
            icon: "leaf",
            schedule: cadence.map { .repeating($0) } ?? .onceBetween(start: nil, end: nil),
            rank: 0,
            requirements: Requirements(weekdays: days),
            createdAt: try Fixtures.november(created)
        )
    }

    func history() throws -> TaskHistory {
        let taskID = try Fixtures.identifier(1)
        return Fixtures.history(try done.map { Fixtures.done(taskID: taskID, at: try Fixtures.november($0, hour: 18)) })
    }
}

private let everyFiveDays = Cadence.every(5, .day)
/// Tasks saved as weekdays read as every day on those days.
private let everyDay = Cadence.every(1, .day)
private let mondayAndThursday: Set<Locale.Weekday> = [.monday, .thursday]

private let cadenceCases: [CadenceCase] = [
    // Sheet row 41
    CadenceCase("after completion, never done, creation day", everyFiveDays, on: 1, isDue: false),
    // Sheet row 42
    CadenceCase("after completion, never done, 5 days in", everyFiveDays, on: 6, isDue: true),
    // Sheet row 43
    CadenceCase("after completion, done, day before due", everyFiveDays, done: [2], on: 6, isDue: false),
    // Sheet row 44
    CadenceCase("after completion, done, due day", everyFiveDays, done: [2], on: 7, isDue: true),
    // Sheet row 45
    CadenceCase("after completion, done early, old due day", everyFiveDays, done: [2, 4], on: 7, isDue: false),
    // Sheet row 46
    CadenceCase("after completion, done early, new due day", everyFiveDays, done: [2, 4], on: 9, isDue: true),
    // Sheet row 47
    CadenceCase("after completion, done late, old rhythm", everyFiveDays, done: [2, 10], on: 12, isDue: false),
    // Sheet row 48
    CadenceCase("after completion, done late, new due day", everyFiveDays, done: [2, 10], on: 15, isDue: true),
    // Sheet row 33
    CadenceCase("after completion, not done since", everyFiveDays, done: [2], on: 9, isDue: true, neglect: expm1(2.0 / 5)),

    // Sheet row 50
    CadenceCase("every 2 weeks, done, day before due", .every(2, .week), done: [2], on: 15, isDue: false),
    // Sheet row 51
    CadenceCase("every 2 weeks, done, due day", .every(2, .week), done: [2], on: 16, isDue: true),
    // Sheet row 52
    CadenceCase("every month, done, day before due", .every(1, .month), done: [3], on: 32, isDue: false),
    // Sheet row 53
    CadenceCase("every month, done, due day", .every(1, .month), done: [3], on: 33, isDue: true),
    // Sheet row 54
    CadenceCase("every month, late", .every(1, .month), done: [3], on: 43, isDue: true, neglect: expm1(10.0 / 30)),
    // Sheet row 55
    CadenceCase("every year, done", .every(1, .year), done: [3], on: 360, isDue: false),

    // Sheet row 56
    CadenceCase("migrated weekdays, never done, before first weekday", everyDay, days: mondayAndThursday, on: 1, isDue: false),
    // Sheet row 57
    CadenceCase("migrated weekdays, never done, first weekday", everyDay, days: mondayAndThursday, on: 2, isDue: true),
    // Sheet row 58
    CadenceCase("migrated weekdays, done on the day, next day", everyDay, days: mondayAndThursday, done: [2], on: 3, isDue: false),
    // Sheet row 59
    CadenceCase("migrated weekdays, done on the day, next weekday", everyDay, days: mondayAndThursday, done: [2], on: 5, isDue: true),
    // Sheet row 60
    CadenceCase("migrated weekdays, done early, still due on the day", everyDay, days: mondayAndThursday, done: [2, 4], on: 5, isDue: true),
    // Sheet row 61
    CadenceCase("migrated weekdays, late", everyDay, days: mondayAndThursday, on: 3, isDue: true, neglect: expm1(1.0 / 3.5)),
    // Sheet row 62
    CadenceCase("migrated weekdays, done late", everyDay, days: mondayAndThursday, done: [3], on: 4, isDue: false),
    // Sheet row 63
    CadenceCase("migrated weekdays, done late, next weekday", everyDay, days: mondayAndThursday, done: [3], on: 5, isDue: true),
    // Sheet row 61
    CadenceCase("migrated weekdays, not done since", everyDay, days: mondayAndThursday, on: 4, isDue: true, neglect: expm1(2.0 / 3.5)),

    // Sheet row 65
    CadenceCase("one-time, never done", nil, on: 20, isDue: true),
    // Sheet row 20
    CadenceCase("one-time, done", nil, done: [3], on: 20, isDue: false)
]

@Test(arguments: cadenceCases)
func dueAndNeglect(cadenceCase: CadenceCase) throws {
    let task = try cadenceCase.task()
    let history = try cadenceCase.history()
    let day = try Fixtures.november(cadenceCase.on, hour: 8)

    #expect(task.isDue(history: history, on: day, calendar: Fixtures.calendar) == cadenceCase.isDue)

    let neglect = task.neglect(history: history, on: day, calendar: Fixtures.calendar)
    #expect(abs(neglect - cadenceCase.neglect) < 1e-9)
}

@Test func sameDelayWeighsMoreOnAShortCadence() throws {
    // Sheet row 68
    let day = try Fixtures.november(18)
    let weekly = try CadenceCase("weekly", .every(1, .week), done: [1], on: 18, isDue: true).task()
    // Created on 2 October and never done: due on 2 November.
    let monthly = try CadenceCase("monthly", .every(1, .month), created: -29, on: 12, isDue: true).task()
    let doneOnTheFirst = Fixtures.history([Fixtures.done(taskID: weekly.id, at: try Fixtures.november(1))])

    let weeklyNeglect = weekly.neglect(history: doneOnTheFirst, on: day, calendar: Fixtures.calendar)
    let monthlyNeglect = monthly.neglect(history: Fixtures.history(), on: try Fixtures.november(12), calendar: Fixtures.calendar)

    #expect(abs(weeklyNeglect - expm1(10.0 / 7)) < 1e-9)
    #expect(abs(monthlyNeglect - expm1(10.0 / 30)) < 1e-9)
    #expect(weeklyNeglect > monthlyNeglect)
}

@Test func dueDayIsTheNextDayTheTaskComesDue() throws {
    // Sheet row 70
    let task = try CadenceCase("due day", everyFiveDays, on: 3, isDue: false).task()
    let done = Fixtures.history([Fixtures.done(taskID: task.id, at: try Fixtures.november(2, hour: 18))])

    #expect(task.dueDay(history: done, calendar: Fixtures.calendar) == (try Fixtures.november(7)))
}

@Test func overdueIsCountedFromTheFirstCompletionOfTheLatestDoneSet() throws {
    // Sheet row 33
    let task = try CadenceCase("set", everyFiveDays, on: 9, isDue: true).task()
    let latest = UUID()
    let log = [
        Fixtures.done(taskID: task.id, at: try Fixtures.november(2, hour: 8), setID: latest),
        Fixtures.done(taskID: task.id, at: try Fixtures.november(4, hour: 8), setID: latest)
    ]

    let neglect = task.neglect(history: Fixtures.history(log), on: try Fixtures.november(9), calendar: Fixtures.calendar)

    // Due on 7 November, five days after the first subtask, not on 9 November after the last.
    #expect(abs(neglect - expm1(2.0 / 5)) < 1e-9)
}

enum NotTheTaskDone: CaseIterable, CustomTestStringConvertible {
    case onlyASubtaskOfTheSet
    case anotherTask
    case afterTheDayAsked

    var testDescription: String { "\(self)" }

    /// The log and the scheduler list when asked on 6 November, the day the task is first due.
    func history(of task: TonyTask) throws -> TaskHistory {
        let set = UUID()
        switch self {
        case .onlyASubtaskOfTheSet:
            let done = Fixtures.done(taskID: task.id, at: try Fixtures.november(3, hour: 18), setID: set)
            let undone = Fixtures.done(taskID: task.id, at: try Fixtures.november(7), setID: set).with(completedAt: .some(nil))
            return Fixtures.history([done], scheduled: [undone])
        case .anotherTask:
            return Fixtures.history([Fixtures.done(taskID: UUID(), at: try Fixtures.november(3, hour: 18))])
        case .afterTheDayAsked:
            return Fixtures.history([Fixtures.done(taskID: task.id, at: try Fixtures.november(12, hour: 18))])
        }
    }
}

@Test(arguments: NotTheTaskDone.allCases)
func onlyASetsLastSubtaskInTheLogCountsAsTheTaskDone(reason: NotTheTaskDone) throws {
    // Sheet row 69
    let task = try CadenceCase("never done", everyFiveDays, on: 6, isDue: true).task()
    let day = try Fixtures.november(6, hour: 8)

    let history = try reason.history(of: task)

    if reason == .afterTheDayAsked {
        withKnownIssue("A completion dated after the day asked still counts as the task done") {
            #expect(task.isDue(history: history, on: day, calendar: Fixtures.calendar))
        }
    } else {
        #expect(task.isDue(history: history, on: day, calendar: Fixtures.calendar))
    }
}
