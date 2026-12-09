import Foundation
import Testing
@testable import TonyCore

// Which tasks get a set on which day. Days are days of November 2026: the 3rd is an office day, the 6th a home working day,
// the 7th a Saturday that is free all day at home.

private func sixTasks() throws -> [TonyTask] {
    try (1...6).map { try Fixtures.task($0, "Task \($0)", rank: $0) }
}

@Test func anOfficeDayGetsNoHomeChores() throws {
    // Sheet row 72
    let tasks = [
        try Fixtures.task(1, "Vacuum", rank: 0, cadence: .every(1, .day), requirements: Requirements(location: .home)),
        try Fixtures.task(2, "Call the bank", rank: 1, cadence: .every(1, .day))
    ]

    let list = try SchedulerScene(tasks, day: 3).schedule()

    #expect(try list.set(of: tasks[0].id).allSatisfy { $0.day != (try Fixtures.november(3)) })
    #expect(list.set(of: tasks[1].id).map(\.day) == [try Fixtures.november(3)])
}

@Test func everyDueTaskGetsASetAndTheOnesWithAnEndDateAreMarked() throws {
    // Sheet row 73
    let deadline = try Fixtures.task(7, "Tax return", rank: 9, cadence: nil, mustHappenBy: try Fixtures.november(8))
    let tasks = try sixTasks() + [deadline]

    let list = try SchedulerScene(tasks).schedule()

    #expect(list.count == 7)
    #expect(list.filter { if case .flexible(_, let by) = $0.timing { by != nil } else { false } }.map(\.taskID) == [deadline.id])
}

@Test func anOverdueTaskOfLowRankComesBeforeAnOnTimeTaskOfTopRank() throws {
    // Sheet row 74
    let onTime = try Fixtures.task(1, "Top rank, just due", rank: 0)
    let overdue = try Fixtures.task(2, "Low rank, long overdue", rank: 5, cadence: .every(1, .day))
    var scene = try SchedulerScene([onTime, overdue])
    scene.log = [Fixtures.done(taskID: onTime.id, at: try Fixtures.november(2, hour: 18))]

    let list = try scene.schedule()

    #expect(try #require(list.set(of: overdue.id).first).scheduledAt < (try #require(list.set(of: onTime.id).first).scheduledAt))
}

// MARK: Not today

/// Saturday 7 November at 8:00, a task and a task that must happen by that evening.
private func refusable() throws -> (setup: Setup, chore: TonyTask, deadline: TonyTask) {
    let chore = try Fixtures.task(1, "Chore")
    let deadline = try Fixtures.task(2, "Tax return", cadence: nil, mustHappenBy: try Fixtures.november(7, hour: 20))
    return (try Setup(tasks: [chore, deadline]), chore, deadline)
}

@Test func notTodayMovesATaskToTheNextDayThatFitsAndCannotRefuseOneWithAnEndDate() async throws {
    // Sheet row 76
    let (setup, chore, deadline) = try refusable()
    await setup.coordinator.start()
    let choreTask = try #require(try await setup.undone(of: chore.id).first)
    let deadlineTask = try #require(try await setup.undone(of: deadline.id).first)

    try await setup.coordinator.record(.notToday, on: choreTask.planItem)
    try await setup.coordinator.record(.notToday, on: deadlineTask.planItem)

    let kept = await setup.kept()
    #expect(try #require(kept.first { $0.taskID == chore.id }).day == (try Fixtures.november(8)))
    #expect(try #require(kept.first { $0.taskID == deadline.id }).scheduledAt == deadlineTask.scheduledAt)
}

// MARK: Done today

struct DoneToday: Sendable, CustomTestStringConvertible {
    var testDescription: String
    var interval: Int
    /// The days of the done subtasks of the set, at 6:00; the last is today.
    var doneDays: [Int]
    var isPlacedToday: Bool
}

private let doneToday = [
    DoneToday(testDescription: "its next set is not due", interval: 5, doneDays: [7], isPlacedToday: false),
    DoneToday(testDescription: "its next set is already due", interval: 3, doneDays: [3, 7], isPlacedToday: true)
]

@Test(arguments: doneToday)
func aTaskDoneTodayIsNotPlacedAgainTodayUnlessItsNextSetIsDue(doneToday: DoneToday) throws {
    // Sheet row 77
    let task = try Fixtures.task(1, "Plants", cadence: .every(doneToday.interval, .day))
    let set = UUID()
    var scene = try SchedulerScene([task])
    scene.log = try doneToday.doneDays.map { Fixtures.done(taskID: task.id, at: try Fixtures.november($0, hour: 6), setID: set) }

    let placed = try scene.schedule().set(of: task.id)

    #expect(try placed.contains { $0.day == (try Fixtures.november(7)) } == doneToday.isPlacedToday)
    #expect(placed.count == 1)
}

// MARK: What a day offers

@Test func aTaskThatNeedsClearWeatherIsNotPlacedOnARainyDay() throws {
    // Sheet row 78
    let run = try Fixtures.task(1, "Run", rank: 0, requirements: Requirements(neededWeather: [.clear, .fair]))
    let haircut = try Fixtures.task(2, "Haircut", rank: 1)
    var scene = try SchedulerScene([run, haircut])
    scene.weather = .rain

    let list = try scene.schedule()

    #expect(try list.set(of: run.id).allSatisfy { $0.day > (try Fixtures.november(7)) })
    #expect(list.set(of: haircut.id).map(\.day) == [try Fixtures.november(7)])
}

@Test func duringWorkOnlyTheLunchBreakFitsASubtask() throws {
    // Sheet row 79
    let friday = try Fixtures.dayContext(day: 6)
    let duringWork = Requirements(windows: [.workday])

    let fitting = friday.blocks.filter { Scheduler.fits(duringWork, in: $0, conditions: friday.conditions) }

    #expect(fitting.map(\.interval) == [DateInterval(start: try Fixtures.november(6, hour: 12, minute: 30), end: try Fixtures.november(6, hour: 13, minute: 30))])
}

enum DoesNotFit: CaseIterable, CustomTestStringConvertible {
    case longerThanAnyBlock
    case freeOnlyAtNight

    var testDescription: String { "\(self)" }

    func day() throws -> DayContext {
        switch self {
        case .longerThanAnyBlock:
            try Fixtures.dayContext(day: 7)
        case .freeOnlyAtNight:
            try Fixtures.dayContext(day: 7, busyIntervals: [DateInterval(start: try Fixtures.november(7, hour: 7), end: try Fixtures.november(7, hour: 23))])
        }
    }

    var duration: TimeInterval {
        switch self {
        case .longerThanAnyBlock: 9 * 3600
        case .freeOnlyAtNight: 30 * 60
        }
    }
}

@Test(arguments: DoesNotFit.allCases)
func aSubtaskLongerThanAnyBlockOrFreeOnlyAtNightFitsNoBlock(reason: DoesNotFit) throws {
    // Sheet row 80
    let task = try Fixtures.task(1, "Deep clean")
    let set = try #require(task.schedulerSet(setID: UUID(), scheduledAt: try Fixtures.november(7))).chain
    let long = set.map { $0.with(duration: reason.duration) }
    let notBefore = try Fixtures.november(7)

    #expect(DayRoom(context: try reason.day(), occupied: [], stretch: nil).layOut(long, notBefore: notBefore) == nil)
    #expect(DayRoom(context: try Fixtures.dayContext(day: 7), occupied: [], stretch: nil).layOut(set, notBefore: notBefore) != nil)
}

@Test func onlyTheUndoneSubtasksOfASetStartedTodayAreLeftToPlace() throws {
    // Sheet row 81
    let laundry = try Fixtures.laundry()
    let set = try #require(laundry.schedulerSet(setID: UUID(), scheduledAt: try Fixtures.november(7, hour: 12))).chain
    var scene = try SchedulerScene([laundry])
    scene.list = [try #require(SchedulerTask.linked(set.dropFirst().map(\.alone)))]
    scene.log = [Fixtures.done(taskID: laundry.id, at: try Fixtures.november(7, hour: 6), subtaskID: set[0].subtaskID, setID: set[0].setID)]

    let list = try scene.schedule()

    #expect(list.count == 1)
    #expect(list.flattened.map(\.name) == ["Move to the dryer", "Fold"])
}

// MARK: Score

@Test func rankZeroIsTheTopAndANegativeRankCountsAsZero() throws {
    // Sheet row 82
    let tasks = try [0, 1, -1].enumerated().map { try Fixtures.task($0.offset + 1, "Task", rank: $0.element) }
    let scene = try SchedulerScene(tasks)
    let scores = try tasks.map { Scheduler.score($0, input: try scene.input(), history: Fixtures.history()) }

    #expect(scores[0] > scores[1])
    #expect(scores[2] == scores[0])
}

@Test func overdueWeighsNoMoreThanTheCap() throws {
    // Sheet row 83
    let daily = try Fixtures.task(1, "Supplements", rank: 0, cadence: .every(1, .day))
    func score(on day: Int) throws -> Double {
        let scene = try SchedulerScene([daily], day: day)
        return Scheduler.score(daily, input: try scene.input(), history: Fixtures.history())
    }

    // Created on 1 November, never done: due on the 2nd.
    #expect(try score(on: 30) == 1 + 10)
    #expect(try score(on: 30) == (try score(on: 29)))
}

@Test(.tags(.toVerify)) func tasksOfTheSameScoreAreOrderedByTaskID() throws {
    // Sheet row 85
    let tasks = [try Fixtures.task(1, "One", rank: 1), try Fixtures.task(2, "Two", rank: 1)]
    let scene = try SchedulerScene(tasks)

    #expect(Scheduler.inOrder(tasks, input: try scene.input(), history: Fixtures.history()).map(\.name) == ["Two", "One"])
    #expect(Scheduler.inOrder(tasks.reversed(), input: try scene.input(), history: Fixtures.history()).map(\.name) == ["Two", "One"])
}
