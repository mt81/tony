import Foundation
import Testing
@testable import TonyCore

// #117: rewritten from the test sheet: selection by completions, goal pressure and Candidate is replaced by the scheduler list.
#if false

/// The tasks that are due and fit the day, best score first. The energy budget then takes them in this order (see SchedulerWeekTests).
/// Days are days of November 2026: the 3rd is an office day, the 6th a home working day,
/// the 7th a Saturday that is free all day at home.
private func selectedNames(
    _ tasks: [TonyTask],
    completions: [Completion] = [],
    day: Int = 7,
    conditions: DayConditions = DayConditions(),
    configuration: SchedulerConfiguration? = nil
) throws -> [String] {
    Scheduler.candidates(
        tasks: tasks,
        completions: completions,
        context: try Fixtures.dayContext(day: day, conditions: conditions),
        now: try Fixtures.november(day, hour: 7),
        calendar: Fixtures.calendar,
        configuration: try configuration ?? Fixtures.configuration()
    )
    .map(\.task.name)
}

private func sixTasks() throws -> [TonyTask] {
    try (1...6).map { try Fixtures.task($0, "Task \($0)", rank: $0) }
}

@Test func officeDayYieldsNoHomeChores() throws {
    let tasks = [
        try Fixtures.task(1, "Vacuum", rank: 0, requirements: Requirements(location: .home)),
        try Fixtures.task(2, "Call the bank", rank: 1)
    ]

    #expect(try selectedNames(tasks, day: 3) == ["Call the bank"])
    #expect(try selectedNames(tasks, day: 7) == ["Vacuum", "Call the bank"])
}

@Test func deadlineTasksAreMarkedAndAllDueTasksAreCandidates() throws {
    let deadline = try Fixtures.task(7, "Tax return", rank: 9, cadence: nil, mustHappenBy: try Fixtures.november(8))
    let tasks = try sixTasks() + [deadline]
    let candidates = Scheduler.candidates(
        tasks: tasks,
        completions: [],
        context: try Fixtures.dayContext(day: 7),
        now: try Fixtures.november(7, hour: 7),
        calendar: Fixtures.calendar,
        configuration: try Fixtures.configuration()
    )

    #expect(candidates.count == 7)
    #expect(candidates.filter(\.hasDeadline).map(\.task.name) == ["Tax return"])
}

@Test func neglectOutweighsRank() throws {
    let recent = try Fixtures.task(1, "Top rank, just due", rank: 0)
    let neglected = try Fixtures.task(2, "Low rank, long overdue", rank: 5)
    let doneOnTheSecond = Completion(id: UUID(), taskID: recent.id, date: try Fixtures.november(2), outcome: .done)

    let names = try selectedNames([recent, neglected], completions: [doneOnTheSecond])

    #expect(names == ["Low rank, long overdue", "Top rank, just due"])
}

@Test func goalPressureRisesAsTheWeekRunsOut() throws {
    let chore = try Fixtures.task(1, "Chore", rank: 0, cadence: .every(1, .day), requirements: Requirements(weekdays: [.saturday]))
    let goal = try Fixtures.task(2, "Gym", rank: 3, goal: Goal(target: 4, period: .week))

    #expect(try selectedNames([chore, goal], day: 7).first == "Gym")

    let threeSessions = try [2, 3, 4].map { day in
        Completion(id: UUID(), taskID: goal.id, date: try Fixtures.november(day), outcome: .done)
    }
    #expect(try selectedNames([chore, goal], completions: threeSessions, day: 7).first == "Chore")
}

@Test func notTodayExcludesATaskUnlessItHasADeadline() throws {
    let chore = try Fixtures.task(1, "Chore")
    let deadline = try Fixtures.task(2, "Tax return", cadence: nil, mustHappenBy: try Fixtures.november(8))
    let refusals = try [chore, deadline].map { task in
        Completion(id: UUID(), taskID: task.id, date: try Fixtures.november(7, hour: 6), outcome: .notToday)
    }

    #expect(try selectedNames([chore, deadline], completions: refusals) == ["Tax return"])
}

@Test func taskDoneTodayIsNotSuggestedAgain() throws {
    let goal = try Fixtures.task(1, "Gym", goal: Goal(target: 4, period: .week))
    let doneThisMorning = Completion(id: UUID(), taskID: goal.id, date: try Fixtures.november(7, hour: 6), outcome: .done)

    #expect(try selectedNames([goal], completions: [doneThisMorning]).isEmpty)
}

@Test func weatherExcludesTasks() throws {
    let run = try Fixtures.task(1, "Run", rank: 0, requirements: Requirements(neededWeather: [.clear, .fair]))
    let haircut = try Fixtures.task(2, "Haircut", rank: 1)
    let walk = try Fixtures.task(3, "Walk", rank: 2)
    let tasks = [run, haircut, walk]

    #expect(try selectedNames(tasks, conditions: DayConditions(weather: .rain)) == ["Haircut", "Walk"])
    #expect(try selectedNames(tasks, conditions: DayConditions(weather: .clear)) == ["Run", "Haircut", "Walk"])
    #expect(try selectedNames(tasks, conditions: DayConditions()) == ["Run", "Haircut", "Walk"])
}

/// During work hours, steps fit only the lunch break.
@Test func stepsDuringWorkHoursFitOnlyTheLunchBreak() throws {
    let duringWork = Requirements(windows: [.workday])
    let longerThanLunch = Subtask(id: try Fixtures.identifier(100), name: "Vacuum", duration: 90 * 60)
    let duringLunch = Subtask(id: try Fixtures.identifier(300), name: "Call", duration: 30 * 60)
    let tasks = [
        try Fixtures.task(1, "Vacuum", rank: 0, requirements: duringWork, steps: [longerThanLunch]),
        try Fixtures.task(3, "Call the bank", rank: 2, requirements: duringWork, steps: [duringLunch])
    ]

    #expect(try selectedNames(tasks, day: 6) == ["Call the bank"])
}

@Test func stepsDoNotFitTheNightOrABlockThatIsTooShort() throws {
    let allDay = Subtask(id: try Fixtures.identifier(100), name: "Deep clean", duration: 9 * 3600)
    let short = Subtask(id: try Fixtures.identifier(200), name: "Tidy", duration: 6 * 3600)
    let tasks = [
        try Fixtures.task(1, "Deep clean", rank: 0, steps: [allDay]),
        try Fixtures.task(2, "Tidy", rank: 1, steps: [short])
    ]

    #expect(try selectedNames(tasks) == ["Tidy"])
}

@Test func stepsDoneTodayAreNotRemaining() throws {
    let task = try Fixtures.laundry()
    let loadDone = Completion(
        id: UUID(),
        taskID: task.id,
        stepID: task.steps[0].id,
        date: try Fixtures.november(7, hour: 6),
        outcome: .done
    )

    let candidates = Scheduler.candidates(
        tasks: [task],
        completions: [loadDone],
        context: try Fixtures.dayContext(day: 7),
        now: try Fixtures.november(7, hour: 7),
        calendar: Fixtures.calendar,
        configuration: try Fixtures.configuration()
    )

    #expect(candidates.first?.remainingSteps.map(\.name) == ["Move to the dryer", "Fold"])
}

// MARK: Score

/// The score of each task as a candidate on the day, by name.
private func scores(_ tasks: [TonyTask], completions: [Completion] = [], day: Int) throws -> [String: Double] {
    let candidates = Scheduler.candidates(
        tasks: tasks,
        completions: completions,
        context: try Fixtures.dayContext(day: day),
        now: try Fixtures.november(day, hour: 7),
        calendar: Fixtures.calendar,
        configuration: try Fixtures.configuration()
    )
    return Dictionary(uniqueKeysWithValues: candidates.map { ($0.task.name, $0.score) })
}

@Test(.tags(.toVerify)) func rankZeroIsTheTopAndANegativeRankCountsAsZero() throws {
    // Due on the day they were created: no neglect, no goal.
    let tasks = [
        try Fixtures.task(1, "First", rank: 0),
        try Fixtures.task(2, "Second", rank: 1),
        try Fixtures.task(3, "Below zero", rank: -3)
    ]

    let scores = try scores(tasks, day: 1)

    #expect(scores == ["First": 1, "Second": 0.5, "Below zero": 1])
}

@Test func neglectIsCappedAtTen() throws {
    let daily = try Fixtures.task(1, "Supplements", rank: 0, cadence: .every(1, .day))

    // Created on 1 November, never done: 29 days overdue on the 30th.
    let scores = try scores([daily], day: 30)

    let score = try #require(scores["Supplements"])
    #expect(score == 1 + 10)
}

struct PressureCase: Sendable, CustomTestStringConvertible {
    var testDescription: String
    var goal: Goal
    var days: Set<Locale.Weekday> = []
    var done: [Int] = []
    var on: Int
    var left: Int
    var allowedDaysLeft: Int

    init(_ testDescription: String, _ goal: Goal, days: Set<Locale.Weekday> = [], done: [Int] = [], on: Int, left: Int, allowedDaysLeft: Int) {
        self.testDescription = testDescription
        self.goal = goal
        self.days = days
        self.done = done
        self.on = on
        self.left = left
        self.allowedDaysLeft = allowedDaysLeft
    }
}

private let mondayWednesdayFriday: Set<Locale.Weekday> = [.monday, .wednesday, .friday]

// Rank 0 scores 1; the pressure comes on top.
private let pressureCases: [PressureCase] = [
    // Monday 2 November: 7 days left; Sunday 8 November: the last one.
    PressureCase("weekly, the first day", Goal(target: 3, period: .week), on: 2, left: 3, allowedDaysLeft: 7),
    PressureCase("weekly, the last day", Goal(target: 3, period: .week), on: 8, left: 3, allowedDaysLeft: 1),
    PressureCase("weekly, allowed days, the first day", Goal(target: 2, period: .week), days: mondayWednesdayFriday, on: 2, left: 2, allowedDaysLeft: 3),
    PressureCase("weekly, allowed days, one done", Goal(target: 2, period: .week), days: mondayWednesdayFriday, done: [2], on: 4, left: 1, allowedDaysLeft: 2),
    PressureCase("weekly, allowed days, none left", Goal(target: 2, period: .week), days: mondayWednesdayFriday, on: 7, left: 2, allowedDaysLeft: 1),
    PressureCase("daily", Goal(target: 1, period: .day), on: 10, left: 1, allowedDaysLeft: 1)
]

@Test(arguments: pressureCases)
func goalPressureIsWhatIsLeftOverTheAllowedDaysLeftInThePeriod(pressureCase: PressureCase) throws {
    let gym = try Fixtures.task(1, "Gym", rank: 0, goal: pressureCase.goal, requirements: Requirements(weekdays: pressureCase.days))
    let completions = try pressureCase.done.map { Completion(id: UUID(), taskID: gym.id, date: try Fixtures.november($0, hour: 18), outcome: .done) }

    let score = try #require(try scores([gym], completions: completions, day: pressureCase.on)["Gym"])

    #expect(abs(score - (1 + Double(pressureCase.left) / Double(pressureCase.allowedDaysLeft))) < 1e-9)
}

@Test func aGoalAddsNoNeglectToItsScore() throws {
    let gym = try Fixtures.task(1, "Gym", rank: 0, goal: Goal(target: 3, period: .week))

    // Created on 1 November, no session since: a repeating task would be overdue by now. Thursday 12 has 4 days left in its week.
    #expect(try scores([gym], day: 12)["Gym"] == 1 + 3.0 / 4)
}

@Test(.tags(.toVerify)) func equalScoresAreOrderedByTaskID() throws {
    let tasks = [try Fixtures.task(1, "One", rank: 1), try Fixtures.task(2, "Two", rank: 1)]

    #expect(try selectedNames(tasks, day: 1) == ["Two", "One"])
    #expect(try selectedNames(tasks.reversed(), day: 1) == ["Two", "One"])
}

#endif
