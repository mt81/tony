import Foundation
import Testing
@testable import TonyCore

private let setID = UUID()

// MARK: Creating a set

@Test func aSetHasOneLinkedTaskPerSubtaskEachWithACopyOfIt() throws {
    // Sheet row 2
    var laundry = try Fixtures.laundry()
    laundry.steps[1].effort = Effort(physical: .moderate, mental: .none, feeling: .tedious)
    let steps = laundry.steps

    let head = try #require(laundry.schedulerSet(setID: setID, scheduledAt: try Fixtures.november(7)))
    let set = head.chain

    #expect(set.map(\.subtaskID) == steps.map(\.id))
    #expect(Set(set.map(\.setID)) == [setID])
    #expect(set.map(\.taskID) == [UUID](repeating: laundry.id, count: 3))
    #expect(set.map(\.name) == steps.map(\.name))
    #expect(set.map(\.duration) == steps.map(\.duration))
    #expect(set.map(\.minimumGapToNextStep) == [45 * 60, 90 * 60, 0])
    #expect(set.map(\.requirements) == steps.map { laundry.requirements.merged(with: $0.requirements) })
    #expect(set.map(\.effort) == steps.map { laundry.effort(of: $0) })
    #expect(set.map(\.completedAt) == [Date?](repeating: nil, count: 3))
}

@Test func aSetOfOneSubtaskHasNoNext() throws {
    // Sheet row 3
    let task = try Fixtures.task(1, "Plants")

    let head = try #require(task.schedulerSet(setID: setID, scheduledAt: try Fixtures.november(7)))

    #expect(head.next == nil)
    #expect(head.subtaskID == task.steps[0].id)
}

// MARK: Completing a set

@Test func theLastSubtaskDoneLogsTheSetAndStartsTheNextOneAtItsDueDay() async throws {
    // Sheet row 5
    let laundry = try Fixtures.dueLaundry()
    let setup = try Setup(routine: Fixtures.routine(), day: 2, tasks: [laundry])
    await setup.coordinator.start()

    for _ in 0..<3 {
        let next = try #require(try await setup.undone(of: laundry.id).first)
        try await setup.coordinator.record(.done, on: next.planItem)
    }

    let log = await setup.repository.taskLog()
    let kept = await setup.repository.schedulerTasks()
    let newSet = kept.set(of: laundry.id)
    #expect(log.map(\.subtaskID) == laundry.steps.map(\.id))
    #expect(Set(log.map(\.setID)).count == 1)
    #expect(newSet.count == 3)
    #expect(Set(newSet.map(\.setID)).isDisjoint(with: log.map(\.setID)))
    // Done on Monday 2 November, every 5 days.
    #expect(try newSet.allSatisfy { $0.day == (try Fixtures.november(7)) })
}

@Test func twoOfThreeSubtasksDoneStartNoNewSet() async throws {
    // Sheet row 6
    let laundry = try Fixtures.dueLaundry()
    let setup = try Setup(routine: Fixtures.routine(), day: 2, tasks: [laundry])
    await setup.coordinator.start()

    for _ in 0..<2 {
        let next = try #require(try await setup.undone(of: laundry.id).first)
        try await setup.coordinator.record(.done, on: next.planItem)
    }

    let kept = await setup.kept()
    let log = await setup.repository.taskLog()
    #expect(kept.map(\.subtaskID) == [laundry.steps[2].id])
    #expect(kept.map(\.setID) == [log[0].setID])
}

enum UndoneSet: CaseIterable, CustomTestStringConvertible {
    case severalTasks
    case dailyTask
    case everyTwoDaysNeverDone

    var testDescription: String { "\(self)" }

    func tasks() throws -> [TonyTask] {
        switch self {
        case .severalTasks:
            return [try Fixtures.task(1, "Plants"), try Fixtures.dueLaundry()]
        case .dailyTask:
            return [try Fixtures.task(1, "Supplements", cadence: .every(1, .day))]
        case .everyTwoDaysNeverDone:
            var task = try Fixtures.task(1, "Gym", cadence: .every(2, .day))
            task.createdAt = try Fixtures.november(7)
            return [task]
        }
    }

    /// The day of the one set, when the case is about where it goes.
    var day: Int? { self == .everyTwoDaysNeverDone ? 9 : nil }
}

@Test(arguments: UndoneSet.allCases)
func schedulingAgainWhileASetIsUndoneMakesNoSecondSet(undone: UndoneSet) throws {
    // Sheet row 7
    let tasks = try undone.tasks()
    var scene = try SchedulerScene(tasks)
    let first = try scene.schedule()

    scene.list = first
    let second = try scene.schedule()

    #expect(first.count == tasks.count)
    #expect(first.flattened.count == tasks.flatMap(\.steps).count)
    #expect(second == first)
    if let day = undone.day {
        #expect(first.map(\.day) == [try Fixtures.november(day)])
    }
}

@Test func aOneTimeTaskDoneIsLoggedAndStartsNoNewSet() async throws {
    // Sheet row 20
    let passport = try Fixtures.task(1, "Passport", cadence: nil)
    let setup = try Setup(tasks: [passport])
    await setup.coordinator.start()
    let next = try #require(try await setup.undone(of: passport.id).first)

    try await setup.coordinator.record(.done, on: next.planItem)

    #expect(await setup.repository.taskLog().map(\.subtaskID) == [passport.steps[0].id])
    #expect(await setup.kept().isEmpty)
}

// MARK: Editing a task

@Test func editedSubtasksChangeTheNextSetOnly() throws {
    // Sheet row 26
    let laundry = try Fixtures.dueLaundry()
    let old = try #require(laundry.schedulerSet(setID: setID, scheduledAt: try Fixtures.november(7, hour: 9)))
    var edited = laundry
    edited.steps = [
        Subtask(id: try Fixtures.identifier(20), name: "Wash", duration: 20 * 60),
        Subtask(id: try Fixtures.identifier(21), name: "Hang", duration: 10 * 60)
    ]
    let loadDone = Fixtures.done(taskID: laundry.id, at: try Fixtures.november(2, hour: 8), subtaskID: laundry.steps[0].id, setID: setID)
    var halfDone = try SchedulerScene([edited])
    let dryer = try #require(old.next)
    let fold = try #require(dryer.next).with(scheduledAt: try Fixtures.november(7, hour: 17))
    // The fold waits for the evening, as the scheduler would have placed it.
    halfDone.list = [try #require(SchedulerTask.linked([dryer.alone, fold]))]
    halfDone.log = [loadDone]

    #expect(try halfDone.schedule() == halfDone.list)

    var allDone = try SchedulerScene([edited])
    let monday = try Fixtures.november(2, hour: 8)
    allDone.log = laundry.steps.map { Fixtures.done(taskID: laundry.id, at: monday, subtaskID: $0.id, setID: setID) }
    let next = try allDone.schedule().set(of: laundry.id)

    #expect(next.map(\.subtaskID) == edited.steps.map(\.id))
    #expect(next.map(\.name) == ["Wash", "Hang"])
    #expect(next.allSatisfy { $0.setID != setID })
}
