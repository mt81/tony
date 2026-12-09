import Foundation
import SwiftData
import Testing
import TonyCore
@testable import TonyStore

private let referenceDate = Date(timeIntervalSince1970: 1_793_577_600)

private func task(_ name: String) -> TonyTask {
    TonyTask(
        id: UUID(),
        name: name,
        icon: "star",
        schedule: .onceBetween(start: nil, end: referenceDate.addingTimeInterval(86_400)),
        rank: 99,
        requirements: Requirements(location: .home, windows: [.evening], weekdays: [.monday, .thursday], neededWeather: [.clear, .fair]),
        steps: [Subtask(id: UUID(), name: name, duration: 30 * 60)],
        createdAt: referenceDate
    )
}

// #117: rewritten from the test sheet
#if false
private func completion(of task: TonyTask, after seconds: TimeInterval = 0) -> Completion {
    Completion(id: UUID(), taskID: task.id, date: referenceDate.addingTimeInterval(seconds), outcome: .done)
}
#endif

/// Saves the named tasks in order and returns them as stored.
private func repository(with names: [String]) async throws -> (SwiftDataRepository, [TonyTask]) {
    let repository = try SwiftDataRepository.inMemory()
    for name in names {
        try await repository.save(task(name))
    }
    return (repository, try await repository.tasks())
}

@Test func newTasksAreAddedAtTheEndInRankOrder() async throws {
    let (_, tasks) = try await repository(with: ["Laundry", "Plants", "Gym"])

    #expect(tasks.map(\.name) == ["Laundry", "Plants", "Gym"])
    #expect(tasks.map(\.rank) == [0, 1, 2])
}

@Test func aStoreInMemoryStartsWithTheTasksItIsGivenInTheirOrder() async throws {
    var laundry = task("Laundry")
    var plants = task("Plants")

    let repository = try SwiftDataRepository.inMemory(holding: [laundry, plants])

    laundry.rank = 0
    plants.rank = 1
    #expect(try await repository.tasks() == [laundry, plants])
}

@Test func savedTaskComesBackUnchangedApartFromItsRank() async throws {
    let repository = try SwiftDataRepository.inMemory()
    var original = task("Laundry")

    try await repository.save(original)

    original.rank = 0
    #expect(try await repository.tasks() == [original])
}

@Test func savingAnExistingTaskUpdatesItAndKeepsItsRank() async throws {
    let (repository, tasks) = try await repository(with: ["Laundry", "Plants"])
    var plants = tasks[1]
    plants.name = "Water the plants"
    plants.schedule = .repeating(.every(5, .day))
    plants.rank = 42

    try await repository.save(plants)

    let stored = try await repository.tasks()
    #expect(stored.map(\.name) == ["Laundry", "Water the plants"])
    #expect(stored[1].cadence == .every(5, .day))
    #expect(stored.map(\.rank) == [0, 1])
}

// #117: rewritten from the test sheet
#if false
@Test func deletingATaskRemovesItAndItsCompletions() async throws {
    let (repository, tasks) = try await repository(with: ["Laundry", "Plants"])
    try await repository.save(completion(of: tasks[0]))
    try await repository.save(completion(of: tasks[1]))

    try await repository.deleteTask(id: tasks[0].id)

    #expect(try await repository.tasks().map(\.name) == ["Plants"])
    #expect(try await repository.completions().map(\.taskID) == [tasks[1].id])
}
#endif

// #117: rewritten from the test sheet
#if false
@Test func deletingCompletionsRemovesOnlyThose() async throws {
    let (repository, tasks) = try await repository(with: ["Laundry", "Plants"])
    let kept = completion(of: tasks[1])
    let deleted = [completion(of: tasks[0]), completion(of: tasks[0], after: 60)]
    for completion in deleted + [kept] {
        try await repository.save(completion)
    }

    try await repository.deleteCompletions(ids: Set(deleted.map(\.id)))

    #expect(try await repository.completions() == [kept])
}
#endif

@Test func reorderingPutsTheTasksInTheGivenOrder() async throws {
    let (repository, tasks) = try await repository(with: ["A", "B", "C"])

    try await repository.reorderTasks([tasks[2].id, tasks[0].id, tasks[1].id])

    let stored = try await repository.tasks()
    #expect(stored.map(\.name) == ["C", "A", "B"])
    #expect(stored.map(\.rank) == [0, 1, 2])
}

@Test func reorderingSomeTasksLeavesTheOthersInPlace() async throws {
    let (repository, tasks) = try await repository(with: ["A", "B", "C", "D", "E"])

    try await repository.reorderTasks([tasks[4].id, tasks[2].id, tasks[0].id])

    #expect(try await repository.tasks().map(\.name) == ["E", "B", "C", "D", "A"])
}

// #117: rewritten from the test sheet
#if false
@Test func completionsComeBackOldestFirst() async throws {
    let (repository, tasks) = try await repository(with: ["Laundry"])
    let later = completion(of: tasks[0], after: 3600)
    let earlier = completion(of: tasks[0])

    try await repository.save(later)
    try await repository.save(earlier)

    #expect(try await repository.completions() == [earlier, later])
}
#endif

@Test func routineIsSavedAndReplaced() async throws {
    let repository = try SwiftDataRepository.inMemory()
    var routine = Routine(
        homeDays: [.monday, .friday],
        officeDays: [.tuesday, .wednesday, .thursday],
        workStart: DateComponents(hour: 9, minute: 0),
        workEnd: DateComponents(hour: 17, minute: 0),
        wakeTime: DateComponents(hour: 7, minute: 0),
        bedtime: DateComponents(hour: 23, minute: 0)
    )

    #expect(try await repository.routine() == nil)

    try await repository.save(routine)
    routine.officeDays = [.tuesday]
    try await repository.save(routine)

    #expect(try await repository.routine() == routine)
}

@Test func preferenceWithTheSameKeyIsReplaced() async throws {
    let repository = try SwiftDataRepository.inMemory()
    let rain = Preference(key: "run.avoid", value: "rain", sourceSentence: "Not in the rain", date: referenceDate)
    let snow = Preference(key: "run.avoid", value: "snow", sourceSentence: "Not in the snow", date: referenceDate)
    let lunch = Preference(key: "lunch.planned", value: "yes", sourceSentence: "Yes", date: referenceDate)

    try await repository.save(rain)
    try await repository.save(lunch)
    try await repository.save(snow)

    #expect(try await repository.preferences() == [lunch, snow])
}

@Test func aSchedulerListThatCantBeReadIsDroppedForAFreshOne() async throws {
    let container = try SwiftDataRepository.container(ModelConfiguration(isStoredInMemoryOnly: true))
    let context = ModelContext(container)
    context.insert(SchedulerListRecord(json: Data(#"[{"placedByUser":true}]"#.utf8)))
    try context.save()
    let repository = SwiftDataRepository(modelContainer: container)

    #expect(try await repository.schedulerTasks().isEmpty)
    #expect(try ModelContext(container).fetch(FetchDescriptor<SchedulerListRecord>()).isEmpty)
}

@Test func dataIsThereForASecondRepositoryOnTheSameStore() async throws {
    let container = try SwiftDataRepository.container(ModelConfiguration(isStoredInMemoryOnly: true))
    let first = SwiftDataRepository(modelContainer: container)
    try await first.save(task("Laundry"))

    let second = SwiftDataRepository(modelContainer: container)

    #expect(try await second.tasks().map(\.name) == ["Laundry"])
}

// #117: rewritten from the test sheet
#if false
@Test func thePlanIsSavedAndReplaced() async throws {
    let repository = try SwiftDataRepository.inMemory()
    let item = DayPlan.Item(
        taskID: UUID(),
        stepID: UUID(),
        interval: DateInterval(start: referenceDate, duration: 1800),
        reason: .earliestFit,
        charge: 82
    )
    var plan = SavedPlan(day: referenceDate, madeAt: referenceDate, pinned: [item], mode: .lighter)

    #expect(try await repository.savedPlan() == nil)

    try await repository.save(plan)
    plan.pinned = []
    try await repository.save(plan)

    #expect(try await repository.savedPlan() == plan)
}
#endif

// MARK: Health

@Test func aNightComesBackAsSavedAndTheSameDayReplacesIt() async throws {
    let repository = try SwiftDataRepository.inMemory()
    let day = referenceDate
    let night = Night(
        day: day,
        interval: DateInterval(start: day.addingTimeInterval(-3600), duration: 8 * 3600),
        minutesAsleep: 450,
        awakenings: 2,
        source: .sleepTracker,
        averageHeartRate: 55
    )
    var shorter = night
    shorter.minutesAsleep = 300
    let nextNight = Night(day: day.addingTimeInterval(86_400), interval: night.interval, minutesAsleep: 420, awakenings: 0, source: .sleepSchedule)

    try await repository.save(night)
    try await repository.save(nextNight)
    try await repository.save(shorter)

    #expect(try await repository.nights() == [shorter, nextNight])
}

@Test func deletingANightRemovesOnlyThatDay() async throws {
    let repository = try SwiftDataRepository.inMemory()
    let first = Night(day: referenceDate, interval: DateInterval(start: referenceDate, duration: 3600), minutesAsleep: 60, awakenings: 0, source: .sleepTracker)
    var second = first
    second.day = referenceDate.addingTimeInterval(86_400)
    try await repository.save(first)
    try await repository.save(second)

    try await repository.deleteNight(on: first.day)
    try await repository.deleteNight(on: first.day.addingTimeInterval(7 * 86_400))

    #expect(try await repository.nights() == [second])
}

@Test func aDayOfWorkoutsComesBackAsSavedAndTheSameDayReplacesIt() async throws {
    let repository = try SwiftDataRepository.inMemory()
    let run = Workout(interval: DateInterval(start: referenceDate.addingTimeInterval(7 * 3600), duration: 3600), intensity: .vigorous)
    let walk = Workout(interval: DateInterval(start: referenceDate.addingTimeInterval(18 * 3600), duration: 1800), intensity: .light)
    let nextDay = WorkoutDay(day: referenceDate.addingTimeInterval(86_400), workouts: [])

    try await repository.save(WorkoutDay(day: referenceDate, workouts: [run]))
    try await repository.save(nextDay)
    try await repository.save(WorkoutDay(day: referenceDate, workouts: [run, walk]))

    #expect(try await repository.workoutDays() == [WorkoutDay(day: referenceDate, workouts: [run, walk]), nextDay])
}
