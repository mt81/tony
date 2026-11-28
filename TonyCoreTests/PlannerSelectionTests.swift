import Foundation
import Testing
@testable import TonyCore

/// The tasks that are due and fit the day, best score first. The energy budget then takes them in this order (see PlannerWeekTests).
/// Days are days of November 2026: the 3rd is an office day, the 6th a home working day,
/// the 7th a Saturday that is free all day at home.
private func selectedNames(
    _ tasks: [TonyTask],
    completions: [Completion] = [],
    day: Int = 7,
    status: DayStatus = .normal,
    conditions: DayConditions = DayConditions(),
    configuration: PlannerConfiguration? = nil
) throws -> [String] {
    Planner.candidates(
        tasks: tasks,
        completions: completions,
        context: try Fixtures.dayContext(day: day, status: status, conditions: conditions),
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
        try Fixtures.task(2, "Call the bank", rank: 1),
    ]

    #expect(try selectedNames(tasks, day: 3) == ["Call the bank"])
    #expect(try selectedNames(tasks, day: 7) == ["Vacuum", "Call the bank"])
}

@Test func deadlineTasksAreMarkedAndAllDueTasksAreCandidates() throws {
    let deadline = try Fixtures.task(7, "Tax return", rank: 9, cadence: nil, mustHappenBy: try Fixtures.november(8))
    let tasks = try sixTasks() + [deadline]
    let candidates = Planner.candidates(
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
    let chore = try Fixtures.task(1, "Chore", rank: 0, cadence: .weekdays([.saturday]))
    let goal = try Fixtures.task(2, "Gym", rank: 3, cadence: .timesPerWeek(4))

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
    let goal = try Fixtures.task(1, "Gym", cadence: .timesPerWeek(4))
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

/// During work hours, active steps fit only the lunch break; background steps fit any time.
@Test func activeStepsNeedFreeTimeAndBackgroundStepsFitWorkHours() throws {
    let duringWork = Requirements(windows: [.workday])
    let longerThanLunch = Step(id: try Fixtures.identifier(100), name: "Vacuum", mode: .active, duration: 90 * 60)
    let duringLunch = Step(id: try Fixtures.identifier(300), name: "Call", mode: .active, duration: 30 * 60)
    let background = Step(id: try Fixtures.identifier(200), name: "Wash", mode: .background, duration: 30 * 60)
    let tasks = [
        try Fixtures.task(1, "Vacuum", rank: 0, requirements: duringWork, steps: [longerThanLunch]),
        try Fixtures.task(2, "Laundry", rank: 1, requirements: duringWork, steps: [background]),
        try Fixtures.task(3, "Call the bank", rank: 2, requirements: duringWork, steps: [duringLunch]),
    ]

    #expect(try selectedNames(tasks, day: 6) == ["Laundry", "Call the bank"])
}

@Test func stepsDoNotFitTheNightOrABlockThatIsTooShort() throws {
    let allDay = Step(id: try Fixtures.identifier(100), name: "Deep clean", mode: .active, duration: 9 * 3600)
    let short = Step(id: try Fixtures.identifier(200), name: "Tidy", mode: .active, duration: 6 * 3600)
    let tasks = [
        try Fixtures.task(1, "Deep clean", rank: 0, steps: [allDay]),
        try Fixtures.task(2, "Tidy", rank: 1, steps: [short]),
    ]

    #expect(try selectedNames(tasks) == ["Tidy"])
}

@Test func stepsDoneTodayAreNotRemaining() throws {
    let task = try Fixtures.laundry()
    let washDone = Completion(
        id: UUID(),
        taskID: task.id,
        stepID: task.steps[0].id,
        date: try Fixtures.november(7, hour: 6),
        outcome: .done
    )

    let candidates = Planner.candidates(
        tasks: [task],
        completions: [washDone],
        context: try Fixtures.dayContext(day: 7),
        now: try Fixtures.november(7, hour: 7),
        calendar: Fixtures.calendar,
        configuration: try Fixtures.configuration()
    )

    #expect(candidates.first?.remainingSteps.map(\.name) == ["Dry", "Fold"])
}

// MARK: Score

/// The score of each task as a candidate on the day, by name.
private func scores(_ tasks: [TonyTask], day: Int) throws -> [String: Double] {
    let candidates = Planner.candidates(
        tasks: tasks,
        completions: [],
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
        try Fixtures.task(3, "Below zero", rank: -3),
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

@Test(.tags(.toVerify)) func goalPressureIsWhatIsLeftOverTheDaysLeftTodayIncluded() throws {
    let gym = try Fixtures.task(1, "Gym", rank: 0, cadence: .timesPerWeek(3))

    // Monday 2 November: 7 days left; Sunday 8 November: the last one.
    #expect(try scores([gym], day: 2)["Gym"] == 1 + 3.0 / 7)
    #expect(try scores([gym], day: 8)["Gym"] == 1 + 3)
}

@Test(.tags(.toVerify)) func equalScoresAreOrderedByTaskID() throws {
    let tasks = [try Fixtures.task(1, "One", rank: 1), try Fixtures.task(2, "Two", rank: 1)]

    #expect(try selectedNames(tasks, day: 1) == ["Two", "One"])
    #expect(try selectedNames(tasks.reversed(), day: 1) == ["Two", "One"])
}
