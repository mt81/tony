import Foundation
import Testing
@testable import TonyCore

// #117: rewritten from the test sheet: goals are gone.
#if false

// Days are days of November 2026: the 1st is a Sunday and the 2nd a Monday. Weeks start on Monday unless the case says Sunday.

private let weekly = Goal(target: 2, period: .week)
private let mondayWednesdayFriday: Set<Locale.Weekday> = [.monday, .wednesday, .friday]
private let mondayAndThursday: Set<Locale.Weekday> = [.monday, .thursday]

struct GoalCase: Sendable, CustomTestStringConvertible {
    var testDescription: String
    var goal: Goal
    var days: Set<Locale.Weekday> = []
    /// Long before the days of the cases, unless the case is about the creation day.
    var created = -60
    var done: [Int] = []
    /// Days with a later, a not today and a skipped completion, none of which counts as done.
    var unfinished: [Int] = []
    var calendar = Fixtures.calendar
    var on: Int
    var isDue: Bool

    init(
        _ testDescription: String,
        _ goal: Goal,
        days: Set<Locale.Weekday> = [],
        created: Int = -60,
        done: [Int] = [],
        unfinished: [Int] = [],
        calendar: Calendar = Fixtures.calendar,
        on: Int,
        isDue: Bool
    ) {
        self.testDescription = testDescription
        self.goal = goal
        self.days = days
        self.created = created
        self.done = done
        self.unfinished = unfinished
        self.calendar = calendar
        self.on = on
        self.isDue = isDue
    }

    func task() throws -> TonyTask {
        TonyTask(
            id: try Fixtures.identifier(1),
            name: "Gym",
            icon: "dumbbell",
            schedule: .goal(goal),
            rank: 0,
            requirements: Requirements(weekdays: days),
            createdAt: try Fixtures.november(created)
        )
    }

    func completions() throws -> [Completion] {
        let taskID = try Fixtures.identifier(1)
        var completions = try done.map { day in
            Completion(id: UUID(), taskID: taskID, date: try Fixtures.november(day, hour: 18), outcome: .done)
        }
        for day in unfinished {
            for outcome in [Completion.Outcome.later, .notToday, .skipped] {
                completions.append(Completion(id: UUID(), taskID: taskID, date: try Fixtures.november(day, hour: 18), outcome: outcome))
            }
        }
        return completions
    }
}

private let daily = Goal(target: 1, period: .day)

// MARK: Due while the target is not met, and the period restarts

private let periodCases: [GoalCase] = [
    GoalCase("daily, nothing done", daily, on: 10, isDue: true),
    GoalCase("daily, done today", daily, done: [10], on: 10, isDue: false),
    GoalCase("daily, done yesterday, nothing carried over", daily, done: [9], on: 10, isDue: true),
    GoalCase("daily, skipped, not done", daily, unfinished: [10], on: 10, isDue: true),

    GoalCase("weekly, nothing done", weekly, on: 4, isDue: true),
    GoalCase("weekly, one of two", weekly, done: [2], on: 4, isDue: true),
    GoalCase("weekly, target met", weekly, done: [2, 3], on: 4, isDue: false),
    GoalCase("weekly, target met on the last day", weekly, done: [2, 3], on: 8, isDue: false),
    GoalCase("weekly, new week, nothing carried over", weekly, done: [2, 3], on: 9, isDue: true),
    GoalCase("weekly, done last week only", weekly, done: [7, 8], on: 9, isDue: true),
    GoalCase("weekly, skipped, not done", weekly, unfinished: [2, 3, 4], on: 5, isDue: true),
    GoalCase("weekly, done later in the week than the day", weekly, done: [2, 8], on: 4, isDue: true),

    // Sunday 1 November: the last day of the Monday week before, the first of the Sunday week.
    GoalCase("weekly, Monday first, Sunday belongs to the week before", Goal(target: 1, period: .week), done: [1], on: 2, isDue: true),
    GoalCase("weekly, Sunday first, Sunday starts the week", Goal(target: 1, period: .week), done: [1], calendar: Fixtures.sundayFirstCalendar, on: 2, isDue: false),
    GoalCase("weekly, Sunday first, Saturday is the week's last day", Goal(target: 1, period: .week), done: [7], calendar: Fixtures.sundayFirstCalendar, on: 8, isDue: true),
    GoalCase("weekly, Monday first, Saturday and Sunday are in the same week", Goal(target: 1, period: .week), done: [7], on: 8, isDue: false)
]

@Test(arguments: periodCases)
func aGoalIsDueWhileItsTargetIsNotMetAndRestartsEachPeriod(goalCase: GoalCase) throws {
    let task = try goalCase.task()

    let isDue = task.isDue(completions: try goalCase.completions(), on: try Fixtures.november(goalCase.on, hour: 8), calendar: goalCase.calendar)

    #expect(isDue == goalCase.isDue)
}

// MARK: At most once a day

private let onceADayCases: [GoalCase] = [
    GoalCase("weekly, done today, short of the target", Goal(target: 3, period: .week), done: [4], on: 4, isDue: false),
    GoalCase("weekly, done yesterday, short of the target", Goal(target: 3, period: .week), done: [3], on: 4, isDue: true),
    GoalCase("weekly with days, done today on an allowed day", Goal(target: 2, period: .week), days: mondayWednesdayFriday, done: [4], on: 4, isDue: false)
]

@Test(arguments: onceADayCases)
func aGoalHappensAtMostOnceADay(goalCase: GoalCase) throws {
    try aGoalIsDueWhileItsTargetIsNotMetAndRestartsEachPeriod(goalCase: goalCase)
}

// MARK: Days, and the sessions a missed day opens

// The week of Monday 2 to Sunday 8 November.
private let daysCases: [GoalCase] = [
    GoalCase("daily, an allowed day", daily, days: [.tuesday], on: 3, isDue: true),
    GoalCase("daily, a day not allowed", daily, days: [.monday], on: 3, isDue: false),

    GoalCase("weekly, an allowed day", weekly, days: mondayWednesdayFriday, done: [2], on: 4, isDue: true),
    GoalCase("weekly, a day not allowed, nothing missed", weekly, days: mondayWednesdayFriday, done: [2], on: 3, isDue: false),
    GoalCase("weekly, an allowed day, target met", weekly, days: mondayWednesdayFriday, done: [2, 3], on: 4, isDue: false),
    GoalCase("weekly, a missed day opens the other days", weekly, days: mondayWednesdayFriday, on: 3, isDue: true),
    GoalCase("weekly, a missed day opens the days until the week's end", weekly, days: mondayWednesdayFriday, on: 8, isDue: true),
    GoalCase("weekly, a day before the creation is not missed", weekly, days: mondayWednesdayFriday, created: 3, on: 3, isDue: false),
    GoalCase("weekly, the creation day itself can be missed", Goal(target: 1, period: .week), days: [.tuesday], created: 3, on: 4, isDue: true),
    GoalCase("weekly, the session of a missed day opened is done", Goal(target: 2, period: .week), days: mondayAndThursday, done: [3], on: 4, isDue: false),
    GoalCase("weekly, the next allowed day is still due", Goal(target: 2, period: .week), days: mondayAndThursday, done: [3], on: 5, isDue: true),
    GoalCase("weekly, another allowed day missed opens another session", Goal(target: 2, period: .week), days: mondayAndThursday, done: [3], on: 6, isDue: true),
    GoalCase("weekly, a day done is not missed", Goal(target: 2, period: .week), days: mondayAndThursday, done: [2], on: 3, isDue: false),
    GoalCase("weekly, last week's missed days open nothing", Goal(target: 2, period: .week), days: mondayAndThursday, done: [9], on: 10, isDue: false),
    GoalCase("weekly, a new week, a missed day opens its own days", Goal(target: 1, period: .week), days: mondayAndThursday, on: 10, isDue: true),
    GoalCase("weekly, Sunday first, a missed Sunday opens the days", weekly, days: [.sunday, .wednesday], calendar: Fixtures.sundayFirstCalendar, on: 3, isDue: true),
    GoalCase("weekly, Monday first, the Sunday before is another week", weekly, days: [.sunday, .wednesday], on: 3, isDue: false)
]

@Test(arguments: daysCases)
func aGoalIsDueOnAllowedDaysAndAMissedDayOpensTheOthersLeftInThePeriod(goalCase: GoalCase) throws {
    try aGoalIsDueWhileItsTargetIsNotMetAndRestartsEachPeriod(goalCase: goalCase)
}

// MARK: Progress

struct ProgressCase: Sendable, CustomTestStringConvertible {
    var testDescription: String
    var goal: Goal
    var days: Set<Locale.Weekday> = []
    var done: [Int] = []
    var calendar = Fixtures.calendar
    var on: Int
    var progress: GoalProgress

    init(
        _ testDescription: String,
        _ goal: Goal,
        days: Set<Locale.Weekday> = [],
        done: [Int] = [],
        calendar: Calendar = Fixtures.calendar,
        on: Int,
        _ doneCount: Int,
        of target: Int,
        allowedDaysLeft: Int
    ) {
        self.testDescription = testDescription
        self.goal = goal
        self.days = days
        self.done = done
        self.calendar = calendar
        self.on = on
        progress = GoalProgress(done: doneCount, target: target, allowedDaysLeft: allowedDaysLeft)
    }
}

// A day counts as left from today included; a Thursday 5 November has Thursday to Sunday left in a Monday week.
private let progressCases: [ProgressCase] = [
    ProgressCase("daily, today", daily, on: 5, 0, of: 1, allowedDaysLeft: 1),
    ProgressCase("daily, done", daily, done: [5], on: 5, 1, of: 1, allowedDaysLeft: 1),
    ProgressCase("weekly, done twice in a day, both count", Goal(target: 3, period: .week), done: [5, 5], on: 5, 2, of: 3, allowedDaysLeft: 4),
    ProgressCase("daily, a day not allowed", daily, days: [.monday], on: 5, 0, of: 1, allowedDaysLeft: 0),

    ProgressCase("weekly, counts this week only", Goal(target: 3, period: .week), done: [4, 9, 11, 13], on: 12, 2, of: 3, allowedDaysLeft: 4),
    ProgressCase("weekly, first day", Goal(target: 3, period: .week), on: 2, 0, of: 3, allowedDaysLeft: 7),
    ProgressCase("weekly, last day", Goal(target: 3, period: .week), on: 8, 0, of: 3, allowedDaysLeft: 1),
    ProgressCase("weekly, Sunday first", Goal(target: 3, period: .week), done: [1, 4], calendar: Fixtures.sundayFirstCalendar, on: 5, 2, of: 3, allowedDaysLeft: 3),
    ProgressCase("weekly, Monday first, Sunday is the week before", Goal(target: 3, period: .week), done: [1, 4], on: 5, 1, of: 3, allowedDaysLeft: 4),
    ProgressCase("weekly, allowed days, today allowed", Goal(target: 2, period: .week), days: mondayWednesdayFriday, on: 4, 0, of: 2, allowedDaysLeft: 2),
    ProgressCase("weekly, allowed days, today not allowed", Goal(target: 2, period: .week), days: mondayWednesdayFriday, on: 3, 0, of: 2, allowedDaysLeft: 2),
    ProgressCase("weekly, allowed days, none left", Goal(target: 2, period: .week), days: mondayWednesdayFriday, on: 7, 0, of: 2, allowedDaysLeft: 0),
    ProgressCase("weekly, allowed days, the first day", Goal(target: 2, period: .week), days: mondayWednesdayFriday, on: 2, 0, of: 2, allowedDaysLeft: 3)
]

@Test(arguments: progressCases)
func goalProgressIsWhatIsDoneAndTheAllowedDaysLeftInThePeriod(progressCase: ProgressCase) throws {
    let goalCase = GoalCase("progress", progressCase.goal, days: progressCase.days, done: progressCase.done, on: progressCase.on, isDue: true)

    let progress = try goalCase.task().goalProgress(completions: try goalCase.completions(), on: try Fixtures.november(progressCase.on, hour: 8), calendar: progressCase.calendar)

    #expect(progress == progressCase.progress)
}

@Test(arguments: [
    Schedule.once(deadline: nil),
    Schedule.repeating(.every(5, .day)),
    Schedule.rest
])
func goalProgressIsNilForATaskThatIsNotAGoal(schedule: Schedule) throws {
    var task = try GoalCase("progress", daily, on: 2, isDue: true).task()
    task.schedule = schedule

    #expect(task.goalProgress(completions: [], on: try Fixtures.november(2), calendar: Fixtures.calendar) == nil)
}

// MARK: Never neglected

@Test(arguments: [daily, weekly])
func aGoalIsNeverNeglected(goal: Goal) throws {
    let task = try GoalCase("neglect", goal, on: 30, isDue: true).task()

    #expect(task.neglect(completions: [], on: try Fixtures.november(40, hour: 8), calendar: Fixtures.calendar) == 0)
}

#endif
