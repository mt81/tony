import Foundation
import Testing
@testable import TonyCore

/// The laundry day is Monday 2 November 2026, a home working day: up at 8:30, work 9:00 to 17:00,
/// three meetings back to back from 10:00 to 11:00 and one at 13:00.
private struct LaundryDay {
    let laundry: TonyTask
    let context: DayContext
    let routine: Routine
    let busyIntervals: [DateInterval]

    init() throws {
        var task = try Fixtures.laundry()
        task.mustHappenBy = nil
        laundry = task

        var routine = Fixtures.routine()
        routine.wakeTime = DateComponents(hour: 8, minute: 30)
        self.routine = routine
        busyIntervals = [
            DateInterval(start: try Fixtures.november(2, hour: 10), duration: 20 * 60),
            DateInterval(start: try Fixtures.november(2, hour: 10, minute: 20), duration: 20 * 60),
            DateInterval(start: try Fixtures.november(2, hour: 10, minute: 40), duration: 20 * 60),
            DateInterval(start: try Fixtures.november(2, hour: 13), duration: 30 * 60),
        ]
        context = try Fixtures.dayContext(day: 2, routine: routine, busyIntervals: busyIntervals)
    }

    func plan(at hour: Int, minute: Int = 0, completions: [Completion] = []) throws -> DayPlan {
        Planner.plan(
            tasks: [laundry],
            completions: completions,
            context: context,
            now: try Fixtures.november(2, hour: hour, minute: minute),
            energy: try Fixtures.energy(routine: routine, busyIntervals: busyIntervals, tasks: [laundry], completions: completions, day: 2),
            calendar: Fixtures.calendar,
            configuration: try Fixtures.configuration()
        )
    }

    func item(_ stepName: String, in plan: DayPlan) throws -> DayPlan.Item {
        let step = try #require(laundry.steps.first { $0.name == stepName })
        return try #require(plan.items.first { $0.stepID == step.id })
    }
}

private func time(_ hour: Int, _ minute: Int = 0) throws -> Date {
    try Fixtures.november(2, hour: hour, minute: minute)
}

@Test func laundryDayIsWashBeforeTenDryAfterElevenFoldInTheEvening() throws {
    let day = try LaundryDay()

    let plan = try day.plan(at: 7)
    let fold = try #require(plan.items.last)

    // Wash and dry run on their own; folding, an active step, takes longer than 15 minutes below full charge.
    #expect(plan.items.map(\.stepID) == day.laundry.steps.map(\.id))
    #expect(plan.items.map(\.interval.start) == [try time(9), try time(11), try time(17)])
    #expect(plan.items.map(\.reason) == [.beforeBlock, .afterBlock, .needsEvening])
    #expect(plan.items.dropLast().map(\.interval.end) == [try time(9, 45), try time(12)])
    #expect(fold.interval.duration > 15 * 60)
    #expect(fold.interval.duration == EnergyModel.duration(of: 15 * 60, atCharge: try #require(fold.charge)).roundedUpToTheMinute)
    #expect(plan.items.allSatisfy { $0.charge != nil })
}

@Test func replanningAtTwoDropsTheMorning() throws {
    let day = try LaundryDay()

    let plan = try day.plan(at: 14)

    #expect(plan.items.map(\.interval.start) == [try time(14), try time(14, 45), try time(17)])
    #expect(try plan.items.allSatisfy { $0.interval.start >= (try time(14)) })
}

@Test func doneStepIsNotPlannedAgainAndTheNextOneWaitsForItToFinish() throws {
    let day = try LaundryDay()
    let wash = try day.item("Wash", in: try day.plan(at: 7))

    let completions = Planner.completions(for: .done, on: wash, of: day.laundry, at: try time(9, 30))
    let plan = try day.plan(at: 9, minute: 30, completions: completions)

    #expect(completions.map(\.stepID) == [wash.stepID])
    #expect(plan.items.count == 2)
    #expect(try day.item("Dry", in: plan).interval.start == (try time(11)))
}

@Test func doneOnTheLastStepCompletesTheTask() throws {
    let day = try LaundryDay()
    let fold = try day.item("Fold", in: try day.plan(at: 7))

    let completions = Planner.completions(for: .done, on: fold, of: day.laundry, at: try time(17, 10))

    #expect(completions.map(\.stepID) == [fold.stepID, nil])
    #expect(try day.plan(at: 18, completions: completions).items.isEmpty)
    #expect(!day.laundry.isDue(completions: completions, on: try Fixtures.november(3), calendar: Fixtures.calendar))
}

@Test func laterMovesTheStepToTheNextFittingBlock() throws {
    let day = try LaundryDay()
    let wash = try day.item("Wash", in: try day.plan(at: 7))

    let completions = Planner.completions(for: .later, on: wash, of: day.laundry, at: try time(9, 5))
    let plan = try day.plan(at: 9, minute: 5, completions: completions)

    #expect(plan.items.map(\.interval.start) == [try time(11), try time(11, 45), try time(17)])
}

@Test func notTodayRemovesTheTaskFromThePlan() throws {
    let day = try LaundryDay()
    let wash = try day.item("Wash", in: try day.plan(at: 7))

    let completions = Planner.completions(for: .notToday, on: wash, of: day.laundry, at: try time(9))

    #expect(try day.plan(at: 9, completions: completions).items.isEmpty)
}

@Test func taskWhoseStepsCannotFitInOrderIsLeftOut() throws {
    let day = try LaundryDay()

    #expect(try day.plan(at: 22, minute: 30).items.isEmpty)
}

@Test func activeStepsDoNotOverlapButBackgroundStepsMay() throws {
    func plannedItems(mode: Step.Mode) throws -> [DayPlan.Item] {
        let tasks = try (1...2).map { number in
            let step = Step(id: try Fixtures.identifier(number * 100), name: "Step", mode: mode, duration: 30 * 60)
            return try Fixtures.task(number, "Task \(number)", rank: number, steps: [step])
        }
        return Planner.plan(
            tasks: tasks,
            completions: [],
            context: try Fixtures.dayContext(day: 7),
            now: try Fixtures.november(7, hour: 7),
            energy: try Fixtures.energy(day: 7),
            calendar: Fixtures.calendar,
            configuration: try Fixtures.configuration()
        )
        .items
    }

    let active = try plannedItems(mode: .active)
    #expect(active.first?.interval.start == (try Fixtures.november(7, hour: 7)))
    #expect(active.last?.interval.start == active.first?.interval.end)
    #expect(try plannedItems(mode: .background).map(\.interval.start) == [try Fixtures.november(7, hour: 7), try Fixtures.november(7, hour: 7)])
}

@Test func finishingATaskEarlyMakesRoomForTheNextCandidate() throws {
    let tasks = try (1...2).map { try Fixtures.task($0, "Task \($0)", rank: $0) }

    func plan(completions: [Completion]) throws -> DayPlan {
        Planner.plan(
            tasks: tasks,
            completions: completions,
            context: try Fixtures.dayContext(day: 7),
            now: try Fixtures.november(7, hour: 8),
            energy: try Fixtures.energy(tasks: tasks, completions: completions, day: 7),
            calendar: Fixtures.calendar,
            configuration: try Fixtures.configuration()
        )
    }

    let before = try plan(completions: []).items
    let first = try #require(before.first)
    let done = Planner.completions(for: .done, on: first, of: tasks[0], at: try Fixtures.november(7, hour: 8))
    let after = try plan(completions: done).items

    #expect(before.map(\.taskID) == [tasks[0].id, tasks[1].id])
    #expect(after.map(\.taskID) == [tasks[1].id])
    #expect(after.first?.interval.start == (try Fixtures.november(7, hour: 8)))
}

@Test func dayPlanRoundTrips() throws {
    let plan = try LaundryDay().plan(at: 7)

    let data = try JSONEncoder().encode(plan)

    #expect(try JSONDecoder().decode(DayPlan.self, from: data) == plan)
}
