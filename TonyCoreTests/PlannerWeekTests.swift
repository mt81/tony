import Foundation
import Testing
@testable import TonyCore

/// The days of November 2026 from `day`, with the fixture routine: the 6th is a Friday worked at home, the 7th a free Saturday.
private func week(
    _ tasks: [TonyTask],
    busyIntervals: [DateInterval] = [],
    day: Int,
    hour: Int = 7,
    dayCount: Int = 2,
    routine: Routine = Fixtures.routine(),
    configuration: PlannerConfiguration? = nil
) throws -> WeekPlan {
    let days = try (0..<dayCount).map { offset in
        try Fixtures.dayContext(day: day + offset, routine: routine, busyIntervals: busyIntervals)
    }
    return Planner.planWeek(
        tasks: tasks,
        completions: [],
        days: days,
        now: try Fixtures.november(day, hour: hour),
        energy: try Fixtures.energy(routine: routine, busyIntervals: busyIntervals, tasks: tasks, day: day, dayCount: dayCount),
        calendar: Fixtures.calendar,
        configuration: try configuration ?? Fixtures.configuration()
    )
}

/// Four hours of meetings back to back on Friday morning.
private func heavyFriday() throws -> [DateInterval] {
    try (9..<13).map { DateInterval(start: try Fixtures.november(6, hour: $0), duration: 3600) }
}

private func taskIDs(_ day: WeekPlan.Day) -> Set<UUID> {
    Set(day.plan.items.map(\.taskID))
}

// MARK: Selection over the week

@Test func aHeavyDayMovesATaskToALighterLaterDay() throws {
    let vacuum = try Fixtures.task(1, "Vacuum")

    let calm = try week([vacuum], day: 6)
    let heavy = try week([vacuum], busyIntervals: heavyFriday(), day: 6)

    #expect(taskIDs(calm.days[0]) == [vacuum.id])
    #expect(taskIDs(heavy.days[0]).isEmpty)
    #expect(taskIDs(heavy.days[1]) == [vacuum.id])
}

@Test func aDeadlineIsNeverDropped() throws {
    let dueFriday = try Fixtures.task(1, "Tax return", cadence: nil, mustHappenBy: try Fixtures.november(6))
    let dueSaturday = try Fixtures.task(2, "Passport", cadence: nil, mustHappenBy: try Fixtures.november(7))

    let plan = try week([dueFriday, dueSaturday], busyIntervals: heavyFriday(), day: 6)

    #expect(taskIDs(plan.days[0]) == [dueFriday.id])
    #expect(taskIDs(plan.days[1]) == [dueSaturday.id])
}

@Test func theBudgetLimitsTheDayAndTheOtherTasksGoLater() throws {
    let moderate = Effort(physical: .moderate, mental: .none, feeling: .neutral)
    let tasks = try (1...6).map { number in
        var task = try Fixtures.task(number, "Task \(number)", rank: number, steps: [Step(id: try Fixtures.identifier(number * 100), name: "Task \(number)", mode: .active, duration: 3600)])
        task.effort = moderate
        return task
    }
    let floor = try Fixtures.configuration().energy.floor
    var weekOff = Fixtures.routine()
    weekOff.homeDays = []
    weekOff.officeDays = []

    let plan = try week(tasks, day: 7, dayCount: 7, routine: weekOff)
    let saturday = plan.days[0].plan.items

    #expect((1..<6).contains(Set(saturday.map(\.taskID)).count))
    #expect(saturday.allSatisfy { ($0.charge ?? 0) >= floor })
    #expect(plan.days.reduce(Set<UUID>()) { $0.union(taskIDs($1)) } == Set(tasks.map(\.id)))
}

@Test func aHigherFloorPlansFewerTasks() throws {
    let tasks = try (1...6).map { try Fixtures.task($0, "Task \($0)", rank: $0) }
    var cautious = try Fixtures.configuration()
    cautious.energy.floor = 70

    let usual = try week(tasks, day: 7, dayCount: 1)
    let fewer = try week(tasks, day: 7, dayCount: 1, configuration: cautious)

    #expect(taskIDs(fewer.days[0]).count < taskIDs(usual.days[0]).count)
}

@Test func eachDayOfTheWeekGetsTheTasksDueOnIt() throws {
    let supplements = try Fixtures.task(1, "Supplements", cadence: .every(1, .day))
    let sheets = try Fixtures.task(2, "Sheets", cadence: .every(1, .week))

    // A week off, so that work does not decide what fits.
    var weekOff = Fixtures.routine()
    weekOff.homeDays = []
    weekOff.officeDays = []

    let plan = try week([supplements, sheets], day: 7, dayCount: 7, routine: weekOff)

    #expect(plan.days.count == 7)
    #expect(plan.days.map(\.date) == (try (7..<14).map { try Fixtures.november($0) }))
    #expect(plan.days.allSatisfy { taskIDs($0).contains(supplements.id) })
    #expect(plan.days.filter { taskIDs($0).contains(sheets.id) }.count == 1)
}

// MARK: Placement with energy

@Test func aLowChargeStepGetsARestProposalBeforeIt() throws {
    let step = Step(id: try Fixtures.identifier(100), name: "Tax return", mode: .active, duration: 30 * 60, requirements: Requirements(windows: [.evening]))
    var task = try Fixtures.task(1, "Tax return", cadence: nil, steps: [step], mustHappenBy: try Fixtures.november(7))
    task.effort = Effort(physical: .none, mental: .none, feeling: .neutral)
    var tired = try Fixtures.configuration()
    tired.energy.floor = 95

    let plan = try week([task], day: 7, dayCount: 1, configuration: tired).days[0].plan
    let item = try #require(plan.items.first)
    let rest = try #require(plan.rests.first)

    #expect(item.interval.start == (try Fixtures.november(7, hour: 17)))
    #expect(rest.beforeStepID == step.id)
    #expect(rest.interval == DateInterval(start: try Fixtures.november(7, hour: 16, minute: 40), end: item.interval.start))
}

@Test func aStepAboveTheFloorGetsNoRestProposal() throws {
    let plan = try week([try Fixtures.task(1, "Vacuum")], day: 7, dayCount: 1).days[0].plan

    #expect(!plan.items.isEmpty)
    #expect(plan.rests.isEmpty)
}

@Test func weekPlanRoundTrips() throws {
    let plan = try week([try Fixtures.task(1, "Vacuum")], day: 7)

    #expect(try JSONDecoder().decode(WeekPlan.self, from: JSONEncoder().encode(plan)) == plan)
}
