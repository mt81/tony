import Foundation
import Testing
import TonyCore
@testable import TonyPresentation

private func plannedDay(tasks: [TonyTask]) async throws -> (coordinator: SchedulerCoordinator, planned: PlannedDay) {
    let clock = try Sample.november(10, hour: 6)
    let coordinator = SchedulerCoordinator(
        repository: FakeRepository(tasks: tasks),
        calendarSource: FakeCalendarSource(events: []),
        weatherSource: FakeWeatherSource(),
        healthSource: FakeHealthSource(),
        calendar: Sample.calendar,
        configuration: try .bundled()
    ) { clock }
    await coordinator.start()
    return (coordinator, try #require(await coordinator.current))
}

private func twoStepTask() throws -> TonyTask {
    var task = try Sample.task(2, "Closet")
    task.steps = [
        Subtask(id: try Sample.identifier(201), name: "Sort", duration: 30 * 60),
        Subtask(id: try Sample.identifier(202), name: "Fold", duration: 30 * 60)
    ]
    return task
}

/// A task with one step reads as the task; with several, as the step.
@Test(arguments: [
    (language: "en", morning: "Check your plan today", step: "Hey, it’s time to Sort", task: "Hey, it’s time to Plants"),
    (language: "fr", morning: "Regarde ton plan du jour", step: "Hé, c’est le moment de Sort", task: "Hé, c’est le moment de Plants")
])
func notificationsAreWordedInTheLanguageOfTheLocale(language: String, morning: String, step: String, task: String) async throws {
    let planned = try await plannedDay(tasks: [try Sample.task(1, "Plants"), try twoStepTask()]).planned

    let bodies = NotificationFeed.notifications(for: planned, calendar: Sample.calendar, locale: Locale(identifier: language)).map(\.body)

    #expect(bodies.filter { $0 == morning }.count == 2)
    #expect(bodies.contains(step))
    #expect(bodies.contains(task))
}

@Test func theFeedHandsTheSchedulerTheWordedNotificationsOfEachPublishedPlan() async throws {
    let (coordinator, planned) = try await plannedDay(tasks: [try Sample.task(1, "Plants"), try Sample.task(2, "Dishes")])
    let scheduler = FakeNotificationScheduler()
    let locale = Locale(identifier: "en")
    let feed = NotificationFeed(coordinator: coordinator, scheduler: scheduler, calendar: Sample.calendar, locale: locale)

    let following = Task { await feed.follow() }
    try await scheduler.untilReplaced(1)
    let item = try #require(planned.plan.undone.first)
    try await coordinator.record(.done, on: item)
    try await scheduler.untilReplaced(2)
    following.cancel()

    let replacements = await scheduler.replacements
    let expectedFirst = NotificationFeed.notifications(for: planned, calendar: Sample.calendar, locale: locale)
    let expectedSecond = NotificationFeed.notifications(for: try #require(await coordinator.current), calendar: Sample.calendar, locale: locale)
    #expect(!expectedFirst.isEmpty)
    #expect(replacements[0] == expectedFirst)
    #expect(replacements[1] == expectedSecond)
    #expect(replacements[1] != replacements[0])
}

@Test func aTaskNotificationCarriesItsStepAndTheMorningSummaryNone() async throws {
    let planned = try await plannedDay(tasks: [try Sample.task(1, "Plants"), try Sample.task(2, "Dishes")]).planned

    let notifications = NotificationFeed.notifications(for: planned, calendar: Sample.calendar, locale: Locale(identifier: "en"))

    let items = planned.week.days.prefix(2).flatMap(\.plan.undone)
    let steps = notifications.compactMap(\.step)
    #expect(!steps.isEmpty)
    #expect(steps.allSatisfy { items.contains($0) })
    #expect(notifications.filter { $0.body == "Check your plan today" }.allSatisfy { $0.step == nil })
    #expect(notifications.filter { $0.body != "Check your plan today" }.allSatisfy { $0.step != nil })
}

@Test func rescheduleReplacesTheNotificationsWithThoseOfTheCurrentPlan() async throws {
    let (coordinator, planned) = try await plannedDay(tasks: [try Sample.task(1, "Plants"), try Sample.task(2, "Dishes")])
    let scheduler = FakeNotificationScheduler()
    let locale = Locale(identifier: "en")
    let feed = NotificationFeed(coordinator: coordinator, scheduler: scheduler, calendar: Sample.calendar, locale: locale)

    await feed.reschedule()

    let expected = NotificationFeed.notifications(for: planned, calendar: Sample.calendar, locale: locale)
    #expect(!expected.isEmpty)
    #expect(await scheduler.replacements == [expected])
}

@Test func aPlanOlderThanTheOneAlreadyScheduledIsNotScheduled() async throws {
    let (coordinator, newer) = try await plannedDay(tasks: [try Sample.task(1, "Plants")])
    var older = newer
    older.plannedAt = newer.plannedAt.addingTimeInterval(-60)
    let scheduler = FakeNotificationScheduler()
    let feed = NotificationFeed(coordinator: coordinator, scheduler: scheduler, calendar: Sample.calendar, locale: Locale(identifier: "en"))

    await feed.schedule(newer)
    await feed.schedule(older)

    #expect(await scheduler.replacements.count == 1)
}

/// Holds its first replacement until released, as a slow system call would.
private actor HoldingNotificationScheduler: NotificationScheduler {
    private(set) var started: [[LocalNotification]] = []
    private(set) var finished: [[LocalNotification]] = []
    private var release: CheckedContinuation<Void, Never>?

    func replace(with notifications: [LocalNotification]) async {
        started.append(notifications)
        if started.count == 1 {
            await withCheckedContinuation { release = $0 }
        }
        finished.append(notifications)
    }

    func releaseFirst() {
        release?.resume()
        release = nil
    }

    /// Waits until `count` replacements have started, at most 2 seconds, so a missing one ends a test instead of hanging it.
    func untilStarted(_ count: Int) async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while started.count < count, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        try #require(started.count >= count)
    }
}

@Test func aReplacementWaitsForThePreviousOneAndTheNewestPlanIsTheLast() async throws {
    let (coordinator, first) = try await plannedDay(tasks: [try Sample.task(1, "Plants"), try Sample.task(2, "Dishes")])
    var second = first
    second.plannedAt = first.plannedAt.addingTimeInterval(8 * 3600)
    let locale = Locale(identifier: "en")
    let expectedFirst = NotificationFeed.notifications(for: first, calendar: Sample.calendar, locale: locale)
    let expectedSecond = NotificationFeed.notifications(for: second, calendar: Sample.calendar, locale: locale)
    try #require(expectedFirst != expectedSecond)
    let scheduler = HoldingNotificationScheduler()
    let feed = NotificationFeed(coordinator: coordinator, scheduler: scheduler, calendar: Sample.calendar, locale: locale)

    let scheduling = [Task { await feed.schedule(first) }]
    try await scheduler.untilStarted(1)
    let later = Task { await feed.schedule(second) }
    try? await Task.sleep(for: .milliseconds(100))
    #expect(await scheduler.started.count == 1)
    await scheduler.releaseFirst()
    for task in scheduling + [later] {
        await task.value
    }

    #expect(await scheduler.finished == [expectedFirst, expectedSecond])
}

@Test func aRefreshThatChangesThePlanReschedulesTheNotificationsOfTheNewPlan() async throws {
    let repository = FakeRepository(tasks: [try Sample.task(1, "Plants")])
    let clock = try Sample.november(10, hour: 6)
    let coordinator = SchedulerCoordinator(
        repository: repository,
        calendarSource: FakeCalendarSource(events: []),
        weatherSource: FakeWeatherSource(),
        healthSource: FakeHealthSource(),
        calendar: Sample.calendar,
        configuration: try .bundled()
    ) { clock }
    await coordinator.start()
    let scheduler = FakeNotificationScheduler()
    let locale = Locale(identifier: "en")
    let feed = NotificationFeed(coordinator: coordinator, scheduler: scheduler, calendar: Sample.calendar, locale: locale)
    await feed.reschedule()

    try await repository.save(try Sample.task(2, "Dishes"))
    await coordinator.refresh()
    await feed.reschedule()

    let replacements = await scheduler.replacements
    let expected = NotificationFeed.notifications(for: try #require(await coordinator.current), calendar: Sample.calendar, locale: locale)
    #expect(replacements.count == 2)
    #expect(replacements.last == expected)
    #expect(replacements.last != replacements.first)
}
