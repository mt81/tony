import Foundation
import Testing
@testable import TonyCore

// #117: rewritten from the test sheet: the week plan, SavedPlan, rests, goals and movedForEnergy are replaced by the scheduler list.
#if false

/// The days of November 2026 from `day`, with the fixture routine: the 6th is a Friday worked at home, the 7th a free Saturday.
private func week(
    _ tasks: [TonyTask],
    busyIntervals: [DateInterval] = [],
    day: Int,
    hour: Int = 7,
    dayCount: Int = 2,
    routine: Routine = Fixtures.routine(),
    configuration: SchedulerConfiguration? = nil
) throws -> WeekPlan {
    let days = try (0..<dayCount).map { offset in
        try Fixtures.dayContext(day: day + offset, routine: routine, busyIntervals: busyIntervals)
    }
    return Scheduler.planWeek(
        tasks: tasks,
        completions: [],
        days: days,
        now: try Fixtures.november(day, hour: hour),
        energy: try Fixtures.energy(routine: routine, busyIntervals: busyIntervals, tasks: tasks, day: day, dayCount: dayCount),
        calendar: Fixtures.calendar,
        configuration: try configuration ?? Fixtures.configuration()
    )
}

/// Meetings back to back on Friday from 9:00 to 22:00.
private func heavyFriday() throws -> [DateInterval] {
    try (9..<22).map { DateInterval(start: try Fixtures.november(6, hour: $0), duration: 3600) }
}

/// Drains high enough for a heavy day of meetings, or a few moderate tasks, to use up the budget.
private func draining() throws -> SchedulerConfiguration {
    var configuration = try Fixtures.configuration()
    configuration.energy.meetingPercentPerHour = 6
    configuration.energy.physicalPercentPerHour.moderate = 20
    return configuration
}

private func taskIDs(_ day: WeekPlan.Day) -> Set<UUID> {
    Set(day.plan.items.map(\.taskID))
}

// MARK: Selection over the week

@Test func aHeavyDaySlidesATaskToTheNextDay() throws {
    let vacuum = try Fixtures.task(1, "Vacuum")

    let calm = try week([vacuum], day: 6)
    let heavy = try week([vacuum], busyIntervals: heavyFriday(), day: 6, configuration: draining())

    #expect(taskIDs(calm.days[0]) == [vacuum.id])
    #expect(taskIDs(heavy.days[0]).isEmpty)
    #expect(taskIDs(heavy.days[1]) == [vacuum.id])
}

@Test func aTaskMovedForTodaysEnergyIsRecordedForTheBriefing() throws {
    let vacuum = try Fixtures.task(1, "Vacuum")

    let calm = try week([vacuum], day: 6)
    let heavy = try week([vacuum], busyIntervals: heavyFriday(), day: 6, configuration: draining())

    #expect(calm.days[0].plan.movedForEnergy.isEmpty)
    #expect(heavy.days[0].plan.movedForEnergy == [vacuum.id])
}

@Test func aDeadlineIsNeverDropped() throws {
    let dueFriday = try Fixtures.task(1, "Tax return", cadence: nil, mustHappenBy: try Fixtures.november(6))
    let dueSaturday = try Fixtures.task(2, "Passport", cadence: nil, mustHappenBy: try Fixtures.november(7))

    let plan = try week([dueFriday, dueSaturday], busyIntervals: heavyFriday(), day: 6, configuration: draining())

    #expect(taskIDs(plan.days[0]) == [dueFriday.id])
    #expect(taskIDs(plan.days[1]) == [dueSaturday.id])
}

@Test func theBudgetLimitsTheDayAndTheOtherTasksGoLater() throws {
    let moderate = Effort(physical: .moderate, mental: .none, feeling: .neutral)
    let tasks = try (1...6).map { number in
        var task = try Fixtures.task(number, "Task \(number)", rank: number, steps: [Subtask(id: try Fixtures.identifier(number * 100), name: "Task \(number)", duration: 3600)])
        task.effort = moderate
        return task
    }
    let floor = try draining().energy.minimumChargePercent
    var weekOff = Fixtures.routine()
    weekOff.homeDays = []
    weekOff.officeDays = []

    let plan = try week(tasks, day: 7, dayCount: 7, routine: weekOff, configuration: draining())
    let saturday = plan.days[0].plan.items

    #expect((1..<6).contains(Set(saturday.map(\.taskID)).count))
    #expect(saturday.allSatisfy { ($0.charge ?? 0) >= floor })
    #expect(plan.days.reduce(Set<UUID>()) { $0.union(taskIDs($1)) } == Set(tasks.map(\.id)))
}

@Test func aHigherFloorPlansFewerTasks() throws {
    let tasks = try (1...6).map { try Fixtures.task($0, "Task \($0)", rank: $0) }
    var cautious = try Fixtures.configuration()
    cautious.energy.minimumChargePercent = 70
    cautious.energy.minimumBedtimeChargePercent = 80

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

// MARK: Days over the week

/// Monday 9 to Sunday 15 November, with a week off, for a task that was never done: the days it is planned on.
private func plannedDays(of task: TonyTask) throws -> [Bool] {
    try week([task], day: 9, dayCount: 7, routine: weekOff()).days.map { taskIDs($0).contains(task.id) }
}

@Test func aRepeatingTaskIsPlannedOnItsAllowedDaysOnly() throws {
    let task = try Fixtures.task(1, "Gym", cadence: .every(1, .day), requirements: Requirements(weekdays: [.monday, .wednesday, .friday]))

    #expect(try plannedDays(of: task) == [true, false, true, false, true, false, false])
}

@Test func aRepeatingTaskWithAnIntervalIsPlannedOnItsMovedDays() throws {
    // Every 2 days on Mondays and Thursdays: Monday 9, then Wednesday 11 is moved to Thursday 12, then Saturday 14 to Monday 16.
    let task = try Fixtures.task(1, "Gym", cadence: .every(2, .day), requirements: Requirements(weekdays: [.monday, .thursday]))

    #expect(try plannedDays(of: task) == [true, false, false, true, false, false, false])
}

@Test func aGoalIsPlannedUntilItsTargetIsMet() throws {
    let task = try Fixtures.task(1, "Gym", cadence: nil, goal: Goal(target: 2, period: .week), requirements: Requirements(weekdays: [.monday, .thursday]))

    #expect(try plannedDays(of: task) == [true, false, false, true, false, false, false])
}

@Test func aDailyGoalIsPlannedEveryDay() throws {
    let task = try Fixtures.task(1, "Stretch", cadence: nil, goal: Goal(target: 1, period: .day))

    #expect(try plannedDays(of: task) == Array(repeating: true, count: 7))
}

// MARK: Placement with energy

@Test func aLowChargeStepGetsARestProposalBeforeIt() throws {
    let step = Subtask(id: try Fixtures.identifier(100), name: "Tax return", duration: 30 * 60, requirements: Requirements(windows: [.evening]))
    var task = try Fixtures.task(1, "Tax return", cadence: nil, steps: [step], mustHappenBy: try Fixtures.november(7))
    task.effort = Effort(physical: .none, mental: .none, feeling: .neutral)
    var tired = try Fixtures.configuration()
    tired.energy.minimumChargePercent = 95
    tired.energy.minimumBedtimeChargePercent = 105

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

// MARK: Budget and order

private func weekOff() -> Routine {
    var routine = Fixtures.routine()
    routine.homeDays = []
    routine.officeDays = []
    return routine
}

@Test func aLargerEveningReservePlansFewerTasks() throws {
    let tasks = try (1...6).map { try Fixtures.task($0, "Task \($0)", rank: $0) }
    var usual = try Fixtures.configuration()
    usual.energy.minimumChargePercent = 0
    usual.energy.minimumBedtimeChargePercent = 0
    var reserved = usual
    reserved.energy.minimumBedtimeChargePercent = 95

    let all = try week(tasks, day: 7, dayCount: 1, configuration: usual)
    let fewer = try week(tasks, day: 7, dayCount: 1, configuration: reserved)

    #expect(taskIDs(fewer.days[0]).count < taskIDs(all.days[0]).count)
}

@Test(.tags(.toVerify)) func deadlineTasksArePlacedBeforeTasksWithAHigherScore() throws {
    let vacuum = try Fixtures.task(1, "Vacuum", rank: 0)
    let passport = try Fixtures.task(2, "Passport", rank: 5, cadence: nil, mustHappenBy: try Fixtures.november(9))

    let items = try week([vacuum, passport], day: 7, dayCount: 1, routine: weekOff()).days[0].plan.items

    #expect(items.map(\.taskID) == [passport.id, vacuum.id])
    #expect(items.first?.interval.start == (try Fixtures.november(7, hour: 7)))
}

// MARK: Sliding to the next day

/// Friday 6, then the free weekend: Saturday 7 and Sunday 8.
private func fridayAndWeekend() throws -> [DayContext] {
    try (6...8).map { try Fixtures.dayContext(day: $0) }
}

@Test func aTaskThatDoesNotFitSlidesToTheNextDayEvenWhenALaterDayIsLighter() throws {
    let vacuum = try Fixtures.task(1, "Vacuum")
    // A heavy Friday, a Saturday with a morning of meetings, then a free Sunday, the lightest.
    let saturdayMorning = try (9..<13).map { DateInterval(start: try Fixtures.november(7, hour: $0), duration: 3600) }

    let plan = try week([vacuum], busyIntervals: try heavyFriday() + saturdayMorning, day: 6, dayCount: 3, configuration: draining())

    #expect(taskIDs(plan.days[0]).isEmpty)
    #expect(taskIDs(plan.days[1]) == [vacuum.id])
}

@Test func slidTasksGoFirstOnTheNextDayAndPushTheOthersOn() throws {
    let everyDay: Set<Locale.Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday]
    let tasks = try (1...6).map { number in
        var task = try Fixtures.task(number, "Task \(number)", rank: number, cadence: .every(1, .day), requirements: Requirements(weekdays: everyDay), steps: [Subtask(id: try Fixtures.identifier(number * 100), name: "Task \(number)", duration: 3600)])
        task.effort = Effort(physical: .moderate, mental: .none, feeling: .neutral)
        return task
    }

    let plan = try week(tasks, day: 7, dayCount: 2, routine: weekOff(), configuration: draining())
    let saturday = taskIDs(plan.days[0])
    let slid = Set(tasks.map(\.id)).subtracting(saturday)

    // Sunday has room for fewer than slid: it takes slid tasks only, and the tasks done on Saturday wait.
    #expect(!slid.isEmpty)
    #expect(!taskIDs(plan.days[1]).isEmpty)
    #expect(taskIDs(plan.days[1]).isSubset(of: slid))
}

@Test func theNextDayKeepsTheDeadlineAndTheCadence() throws {
    let days = try fridayAndWeekend()
    let bySaturday = try Fixtures.task(1, "Passport", cadence: nil, mustHappenBy: try Fixtures.november(7))
    let byFriday = try Fixtures.task(2, "Tax return", cadence: nil, mustHappenBy: try Fixtures.november(6))
    var sundays = try Fixtures.task(3, "Call home", cadence: .every(1, .day), requirements: Requirements(weekdays: [.sunday]))
    sundays.createdAt = try Fixtures.november(7)

    #expect(Scheduler.nextLaterDay(for: bySaturday, after: 0, days: days, completions: [], calendar: Fixtures.calendar) == 1)
    #expect(Scheduler.nextLaterDay(for: byFriday, after: 0, days: days, completions: [], calendar: Fixtures.calendar) == nil)
    #expect(Scheduler.nextLaterDay(for: sundays, after: 0, days: days, completions: [], calendar: Fixtures.calendar) == 2)
}

@Test(.tags(.toVerify)) func notTodayWithNoLaterDayTakesTheTaskOffTheWeek() throws {
    let market = try Fixtures.task(1, "Market")
    // Sunday is taken all day, so no later day fits.
    let sunday = DateInterval(start: try Fixtures.november(8), end: try Fixtures.november(9))
    let days = [try Fixtures.dayContext(day: 7), try Fixtures.dayContext(day: 8, busyIntervals: [sunday])]
    let energy = try Fixtures.energy(busyIntervals: [sunday], tasks: [market], day: 7, dayCount: 2)
    let configuration = try Fixtures.configuration()
    let seven = try Fixtures.november(7, hour: 7)
    func input(completions: [Completion], today: SavedPlan?) -> PlanInput {
        PlanInput(tasks: [market], completions: completions, days: days, now: seven, energy: energy, calendar: Fixtures.calendar, configuration: configuration, today: today)
    }
    let planned = Scheduler.plan(input(completions: [], today: nil))
    let notToday = Completion(id: UUID(), taskID: market.id, date: seven, outcome: .notToday)

    let refused = Scheduler.plan(input(completions: [notToday], today: SavedPlan(day: try Fixtures.november(7), madeAt: seven, pinned: planned.pinned)))

    #expect(taskIDs(planned.week.days[0]) == [market.id])
    #expect(refused.week.days.allSatisfy { taskIDs($0).isEmpty })
}

// MARK: Rests

private func tired() throws -> SchedulerConfiguration {
    var configuration = try Fixtures.configuration()
    configuration.energy.minimumChargePercent = 95
    configuration.energy.minimumBedtimeChargePercent = 105
    return configuration
}

/// A task of no effort due by Saturday, in the evening.
private func eveningDeadline(_ number: Int, _ name: String, due day: Int = 7, requirements: Requirements = Requirements()) throws -> TonyTask {
    let step = Subtask(id: try Fixtures.identifier(number * 100), name: name, duration: 30 * 60, requirements: Requirements(windows: [.evening]))
    var task = try Fixtures.task(number, name, cadence: nil, requirements: requirements, steps: [step], mustHappenBy: try Fixtures.november(day))
    task.effort = Effort(physical: .none, mental: .none, feeling: .neutral)
    return task
}

@Test(.tags(.toVerify)) func onlyTodayGetsARestProposal() throws {
    let callHome = try eveningDeadline(1, "Call home", due: 8, requirements: Requirements(weekdays: [.sunday]))

    let fromSaturday = try week([callHome], day: 7, dayCount: 2, configuration: tired())
    let fromSunday = try week([callHome], day: 8, dayCount: 1, configuration: tired())

    #expect(taskIDs(fromSaturday.days[1]) == [callHome.id])
    #expect(fromSaturday.days[1].plan.rests.isEmpty)
    #expect(fromSunday.days[0].plan.rests.count == 1)
}

@Test(.tags(.toVerify)) func noRestWhenTheTimeBeforeTheStepIsNotFree() throws {
    let taxReturn = try eveningDeadline(1, "Tax return")
    let meeting = DateInterval(start: try Fixtures.november(7, hour: 16, minute: 30), end: try Fixtures.november(7, hour: 17))

    let plan = try week([taxReturn], busyIntervals: [meeting], day: 7, dayCount: 1, configuration: tired()).days[0].plan

    #expect(plan.items.first?.interval.start == (try Fixtures.november(7, hour: 17)))
    #expect(plan.rests.isEmpty)
}

@Test(.tags(.toVerify)) func aDayGetsAtMostOneRestProposal() throws {
    let tasks = [try eveningDeadline(1, "Tax return"), try eveningDeadline(2, "Passport")]

    let plan = try week(tasks, day: 7, dayCount: 1, configuration: tired()).days[0].plan

    #expect(plan.items.count == 2)
    #expect(plan.rests.count == 1)
}

// MARK: Rest tasks

private func nap() throws -> TonyTask {
    TonyTask(
        id: try Fixtures.identifier(50),
        name: "Nap",
        icon: "bed.double",
        schedule: .rest,
        rank: 0,
        steps: [Subtask(id: try Fixtures.identifier(5000), name: "Nap", duration: 20 * 60)],
        createdAt: try Fixtures.november(7)
    )
}

@Test func aDoneNapCountsAsSleep() throws {
    let nap = try nap()

    #expect(Scheduler.activityKind(of: nap.steps[0], in: nap) == .nap)
}

@Test(.tags(.toVerify)) func theSchedulerNeverPlansARestTaskByItself() throws {
    let plan = try week([try nap()], day: 7, dayCount: 2)

    #expect(plan.days.allSatisfy { $0.plan.items.isEmpty })
}

#endif
