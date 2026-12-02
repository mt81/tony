import Foundation
import Testing
@testable import TonyCore

/// Tuesday 10 November 2026, planned at `now`, with the routine's wake time at 7:00.
private func planned(
    now: Date,
    today: [DayPlan.Item] = [],
    todayRests: [DayPlan.Rest] = [],
    tomorrow: [DayPlan.Item] = [],
    afterTomorrow: [DayPlan.Item] = [],
    emptyWeek: Bool = false,
    completions: [Completion] = [],
    unchecked: [TonyTask] = []
) throws -> PlannedDay {
    let week = emptyWeek ? WeekPlan(days: []) : WeekPlan(days: [
        WeekPlan.Day(date: try Fixtures.november(10), plan: DayPlan(items: today, rests: todayRests)),
        WeekPlan.Day(date: try Fixtures.november(11), plan: DayPlan(items: tomorrow)),
        WeekPlan.Day(date: try Fixtures.november(12), plan: DayPlan(items: afterTomorrow)),
    ])
    return PlannedDay(
        plannedAt: now,
        context: try Fixtures.dayContext(day: 10),
        routine: Fixtures.routine(),
        plan: week.days.first?.plan ?? DayPlan(items: []),
        week: week,
        tasks: [],
        completions: completions,
        events: [],
        unchecked: unchecked
    )
}

private func item(_ number: Int, day: Int, hour: Int, minute: Int = 0) throws -> DayPlan.Item {
    DayPlan.Item(
        taskID: try Fixtures.identifier(number),
        stepID: try Fixtures.identifier(number * 100),
        interval: DateInterval(start: try Fixtures.november(day, hour: hour, minute: minute), duration: 30 * 60),
        reason: .earliestFit
    )
}

private func schedule(_ planned: PlannedDay) -> [PlannedNotification] {
    PlannedNotification.schedule(for: planned, calendar: Fixtures.calendar).sorted { $0.date < $1.date }
}

private func stepNotifications(_ notifications: [PlannedNotification]) -> [PlannedNotification] {
    notifications.filter { $0.kind != .morningSummary }
}

@Test func beforeWakeTimeTheMorningSummaryComesTodayAndTomorrow() throws {
    let notifications = schedule(try planned(now: try Fixtures.november(10, hour: 5)))

    #expect(notifications.map(\.kind) == [.morningSummary, .morningSummary])
    #expect(notifications.map(\.date) == [try Fixtures.november(10, hour: 7), try Fixtures.november(11, hour: 7)])
}

@Test func afterWakeTimeOnlyTomorrowsMorningSummaryComes() throws {
    let notifications = schedule(try planned(now: try Fixtures.november(10, hour: 8)))

    #expect(notifications.map(\.kind) == [.morningSummary])
    #expect(notifications.map(\.date) == [try Fixtures.november(11, hour: 7)])
}

/// Steps at 9:00, 10:30 and 14:00; only those that have not started come.
@Test(arguments: [
    (nowHour: 8, nowMinute: 0, expected: [(9, 0), (10, 30), (14, 0)]),
    (nowHour: 9, nowMinute: 30, expected: [(10, 30), (14, 0)]),
    (nowHour: 14, nowMinute: 30, expected: []),
])
func eachStepStillToStartGetsANotificationAtItsStart(nowHour: Int, nowMinute: Int, expected: [(Int, Int)]) throws {
    let day = try planned(
        now: try Fixtures.november(10, hour: nowHour, minute: nowMinute),
        today: [try item(1, day: 10, hour: 9), try item(2, day: 10, hour: 10, minute: 30), try item(3, day: 10, hour: 14)]
    )

    let steps = stepNotifications(schedule(day))

    #expect(steps.map(\.date) == (try expected.map { try Fixtures.november(10, hour: $0.0, minute: $0.1) }))
    #expect(steps.allSatisfy { if case .step = $0.kind { true } else { false } })
}

@Test func aStepCarriesItsTaskAndStepIdentifiers() throws {
    let day = try planned(now: try Fixtures.november(10, hour: 8), today: [try item(1, day: 10, hour: 9)])

    let steps = stepNotifications(schedule(day))

    #expect(steps.map(\.kind) == [.step(taskID: try Fixtures.identifier(1), stepID: try Fixtures.identifier(100))])
}

@Test func aStepDoneTodayGetsNone() throws {
    let done = Completion(id: UUID(), taskID: try Fixtures.identifier(1), stepID: try Fixtures.identifier(100), date: try Fixtures.november(10, hour: 7), outcome: .done)
    let day = try planned(
        now: try Fixtures.november(10, hour: 8),
        today: [try item(1, day: 10, hour: 9), try item(2, day: 10, hour: 10)],
        completions: [done]
    )

    let steps = stepNotifications(schedule(day))

    #expect(steps.map(\.date) == [try Fixtures.november(10, hour: 10)])
}

@Test func tomorrowsStepsComeAndTheDaysAfterDoNot() throws {
    let day = try planned(
        now: try Fixtures.november(10, hour: 8),
        tomorrow: [try item(1, day: 11, hour: 9)],
        afterTomorrow: [try item(2, day: 12, hour: 9)]
    )

    let steps = stepNotifications(schedule(day))

    #expect(steps.map(\.date) == [try Fixtures.november(11, hour: 9)])
}

@Test func aProposedRestGetsNone() throws {
    let rest = DayPlan.Rest(
        interval: DateInterval(start: try Fixtures.november(10, hour: 12), duration: 30 * 60),
        beforeStepID: try Fixtures.identifier(100)
    )
    let day = try planned(now: try Fixtures.november(10, hour: 8), today: [try item(1, day: 10, hour: 13)], todayRests: [rest])

    let steps = stepNotifications(schedule(day))

    #expect(steps.map(\.date) == [try Fixtures.november(10, hour: 13)])
}

@Test func whileYesterdaysTasksAreUncheckedTheDraftsStepsComeAsWell() throws {
    let day = try planned(
        now: try Fixtures.november(10, hour: 5),
        today: [try item(1, day: 10, hour: 9)],
        tomorrow: [try item(2, day: 11, hour: 9)],
        unchecked: [try Fixtures.task(1, "Dishes")]
    )

    let notifications = schedule(day)

    #expect(notifications.map(\.date) == [
        try Fixtures.november(10, hour: 7), try Fixtures.november(10, hour: 9),
        try Fixtures.november(11, hour: 7), try Fixtures.november(11, hour: 9),
    ])
    #expect(stepNotifications(notifications).count == 2)
}

/// The coordinator publishes no week while yesterday's tasks wait.
@Test func theMorningSummariesComeEvenWhenThePlanHasNoWeek() throws {
    let day = try planned(now: try Fixtures.november(10, hour: 5), emptyWeek: true, unchecked: [try Fixtures.task(1, "Dishes")])

    let notifications = schedule(day)

    #expect(notifications.map(\.kind) == [.morningSummary, .morningSummary])
    #expect(notifications.map(\.date) == [try Fixtures.november(10, hour: 7), try Fixtures.november(11, hour: 7)])
}

@Test func identifiersAreStableForTheSamePlanAndDistinctPerStepAndPerDay() throws {
    let day = try planned(
        now: try Fixtures.november(10, hour: 5),
        today: [try item(1, day: 10, hour: 9), try item(2, day: 10, hour: 10)],
        tomorrow: [try item(1, day: 11, hour: 9)]
    )

    let first = schedule(day).map(\.id)
    let again = schedule(day).map(\.id)

    #expect(first == again)
    #expect(first.count == 5)
    #expect(Set(first).count == first.count)
}

/// The spec doesn't say whether a notification due at the very minute the plan is made still comes.
@Test(.tags(.toVerify)) func nothingComesForTheMomentThePlanIsMade() throws {
    let day = try planned(
        now: try Fixtures.november(10, hour: 7),
        today: [try item(1, day: 10, hour: 7)]
    )

    let notifications = schedule(day)

    #expect(notifications.map(\.date) == [try Fixtures.november(11, hour: 7)])
}
