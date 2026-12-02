import Foundation
import Testing
@testable import TonyCore

private func expectRoundTrip<Value: Codable & Sendable & Equatable>(_ value: Value) throws {
    let data = try JSONEncoder().encode(value)
    let decoded = try JSONDecoder().decode(Value.self, from: data)
    #expect(decoded == value)
}

@Test func taskWithStepsAndRequirementsRoundTrips() throws {
    var task = try Fixtures.laundry()
    task.requirements.weekdays = [.monday, .thursday]
    try expectRoundTrip(task)
}

@Test func taskWithoutOptionalFieldsRoundTrips() throws {
    let task = TonyTask(
        id: try Fixtures.identifier(5),
        name: "Renew passport",
        icon: "doc",
        schedule: .once(deadline: nil),
        rank: 3,
        createdAt: try Fixtures.november(1)
    )
    try expectRoundTrip(task)
}

@Test(arguments: [
    Schedule.once(deadline: nil),
    Schedule.once(deadline: Fixtures.date(november: 8)),
    Schedule.repeating(.every(5, .day)),
    Schedule.repeating(Cadence(interval: Cadence.Interval(count: 1, unit: .month), countedFrom: .schedule(from: Fixtures.date(november: 15)))),
    Schedule.goal(Goal(target: 3, period: .week)),
    Schedule.goal(Goal(target: 1, period: .day)),
    Schedule.rest,
])
func scheduleRoundTrips(schedule: Schedule) throws {
    try expectRoundTrip(schedule)
}

@Test(arguments: [
    Schedule.once(deadline: Fixtures.date(november: 8)),
    Schedule.repeating(.every(5, .day)),
    Schedule.goal(Goal(target: 3, period: .week)),
    Schedule.rest,
])
func taskWithAScheduleAndDaysRoundTrips(schedule: Schedule) throws {
    var task = try Fixtures.laundry()
    task.schedule = schedule
    task.requirements.weekdays = [.tuesday, .saturday]

    try expectRoundTrip(task)
}

@Test func requirementsWithDaysRoundTrip() throws {
    try expectRoundTrip(Requirements(location: .home, windows: [.evening], weekdays: [.monday, .sunday], neededWeather: [.rain]))
}

@Test(arguments: Completion.Outcome.allCases)
func completionRoundTrips(outcome: Completion.Outcome) throws {
    let completion = Completion(
        id: try Fixtures.identifier(6),
        taskID: try Fixtures.identifier(1),
        stepID: try Fixtures.identifier(2),
        date: try Fixtures.november(3, hour: 8, minute: 30),
        outcome: outcome
    )
    try expectRoundTrip(completion)
}

@Test func routineRoundTrips() throws {
    try expectRoundTrip(Fixtures.routine())
}

@Test func preferenceRoundTrips() throws {
    let preference = Preference(
        key: "run.avoid",
        value: "rain",
        sourceSentence: "Not in the rain",
        date: try Fixtures.november(3)
    )
    try expectRoundTrip(preference)
}

/// Also saved with the budget flag, which is no longer read.
@Test func requirementsSavedBeforeDaysExistedReadAsAnyDay() throws {
    let saved = Data(#"{"windows":["morning"],"neededWeather":[]}"#.utf8)

    #expect(try JSONDecoder().decode(Requirements.self, from: saved) == Requirements(windows: [.morning]))
}

@Test func requirementsSavedBeforeNeededWeatherReadAsAnyWeather() throws {
    let saved = Data(#"{"windows":["morning"],"avoidedWeather":["rain"],"costsMoney":false}"#.utf8)

    #expect(try JSONDecoder().decode(Requirements.self, from: saved) == Requirements(windows: [.morning]))
}

@Test func contextDimensionsRoundTrip() throws {
    try expectRoundTrip(Location.allCases)
    try expectRoundTrip(Availability.allCases)
    try expectRoundTrip(Window.allCases)
    try expectRoundTrip(WeatherCondition.allCases)
}

@Test func aTaskSavedBeforeEffortExistedReadsWithTheDefaultEffort() throws {
    var task = try Fixtures.laundry()
    task.effort = Effort(physical: .hard, mental: .demanding, feeling: .stressful)
    var saved = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(task)) as? [String: Any])
    saved["effort"] = nil

    let read = try JSONDecoder().decode(TonyTask.self, from: JSONSerialization.data(withJSONObject: saved))

    #expect(read.effort == Effort())
    try expectRoundTrip(task)
}

/// A task saved when steps were active or background, with these steps.
private func savedTask(steps: [[String: Any]]) throws -> TonyTask {
    var saved = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(Fixtures.laundry())) as? [String: Any])
    let requirements = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Requirements()))
    saved["steps"] = try steps.enumerated().map { index, step in
        var step = step
        step["id"] = try Fixtures.identifier(10 + index).uuidString
        step["requirements"] = requirements
        return step
    }
    return try JSONDecoder().decode(TonyTask.self, from: JSONSerialization.data(withJSONObject: saved))
}

@Test func aSavedBackgroundStepReadsAsAWaitAfterTheStepBefore() throws {
    let task = try savedTask(steps: [
        ["name": "Load", "mode": "active", "duration": 600, "minimumGapToNextStep": 0],
        ["name": "Wash", "mode": "background", "duration": 2700, "minimumGapToNextStep": 300],
        ["name": "Move to the dryer", "mode": "active", "duration": 300, "minimumGapToNextStep": 0],
        ["name": "Dry", "mode": "background", "duration": 3600, "minimumGapToNextStep": 0],
        ["name": "Fold", "mode": "active", "duration": 900, "minimumGapToNextStep": 0],
    ])

    #expect(task.steps.map(\.name) == ["Load", "Move to the dryer", "Fold"])
    #expect(task.steps.map(\.minimumGapToNextStep) == [3000, 3600, 0])
}

@Test func aSavedBackgroundStepThatStartsOrEndsATaskIsDropped() throws {
    let task = try savedTask(steps: [
        ["name": "Soak", "mode": "background", "duration": 1800, "minimumGapToNextStep": 0],
        ["name": "Mop the floor", "mode": "active", "duration": 1200, "minimumGapToNextStep": 0],
        ["name": "Let it dry", "mode": "background", "duration": 1800, "minimumGapToNextStep": 0],
    ])

    #expect(task.steps.map(\.name) == ["Mop the floor"])
    #expect(task.steps.map(\.minimumGapToNextStep) == [0])
}

@Test func aStepsOwnEffortWinsOverItsTasks() throws {
    var task = try Fixtures.laundry()
    task.effort = Effort(physical: .light, mental: .none, feeling: .tedious)
    task.steps[0].effort = Effort(physical: .moderate, mental: .none, feeling: .neutral)

    #expect(task.effort(of: task.steps[0]) == Effort(physical: .moderate, mental: .none, feeling: .neutral))
    #expect(task.effort(of: task.steps[1]) == task.effort)
}

@Test func whatWasReadFillsTheEffortAndTheFallbackTheRest() {
    let read = EffortReading(feeling: .enjoyable)
    let catalogue = Effort(physical: .moderate, mental: .none, feeling: .tedious)

    #expect(read.filling(catalogue) == Effort(physical: .moderate, mental: .none, feeling: .enjoyable))
    #expect(EffortReading().isEmpty)
    #expect(!read.isEmpty)
}
