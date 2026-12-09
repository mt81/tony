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

/// The dates of the morning notifications of a plan, today's first.
private func mornings(of planned: PlannedDay) -> [Date] {
    PlannedNotification.schedule(for: planned, calendar: Sample.calendar).filter { $0.kind == .morningSummary }.map(\.date)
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
    // Notion row 17
    let (coordinator, planned) = try await plannedDay(tasks: [try Sample.task(1, "Plants"), try Sample.task(2, "Dishes")])
    let scheduler = FakeNotificationScheduler()
    let locale = Locale(identifier: "en")
    let briefing = "Plants, then Dishes."
    let writer = BriefingWriter(service: FakeLanguageService(briefing: briefing))
    let feed = NotificationFeed(coordinator: coordinator, scheduler: scheduler, briefingWriter: writer, calendar: Sample.calendar, locale: locale)

    let following = Task { await feed.follow() }
    try await scheduler.untilReplaced(1)
    let item = try #require(planned.plan.undone.first)
    try await coordinator.record(.done, on: item)
    try await scheduler.untilReplaced(2)
    following.cancel()

    let replacements = await scheduler.replacements
    let current = try #require(await coordinator.current)
    func expected(_ planned: PlannedDay) -> [LocalNotification] {
        let briefings = Dictionary(uniqueKeysWithValues: mornings(of: planned).map { ($0, briefing) })
        return NotificationFeed.notifications(for: planned, briefings: briefings, calendar: Sample.calendar, locale: locale)
    }
    #expect(!expected(planned).isEmpty)
    #expect(replacements[0] == expected(planned))
    #expect(replacements[1] == expected(current))
    #expect(replacements[1] != replacements[0])
    #expect(replacements[0].filter { $0.step == nil }.map(\.body) == [briefing, briefing])
}

@Test(arguments: [("en", "Check your plan today"), ("fr", "Regarde ton plan du jour")])
func withoutAValidBriefingTheMorningNotificationSaysToCheckThePlan(language: String, expected: String) async throws {
    // Notion row 18
    let (coordinator, _) = try await plannedDay(tasks: [try Sample.task(1, "Plants")])
    let scheduler = FakeNotificationScheduler()
    let writer = BriefingWriter(service: FakeLanguageService())
    let feed = NotificationFeed(coordinator: coordinator, scheduler: scheduler, briefingWriter: writer, calendar: Sample.calendar, locale: Locale(identifier: language))

    await feed.reschedule()

    let morning = try #require(await scheduler.replacements.first).filter { $0.step == nil }
    #expect(morning.map(\.body) == [expected, expected])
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
    let feed = NotificationFeed(coordinator: coordinator, scheduler: scheduler, briefingWriter: BriefingWriter(service: nil), calendar: Sample.calendar, locale: locale)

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
    let feed = NotificationFeed(coordinator: coordinator, scheduler: scheduler, briefingWriter: BriefingWriter(service: nil), calendar: Sample.calendar, locale: Locale(identifier: "en"))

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
    let feed = NotificationFeed(coordinator: coordinator, scheduler: scheduler, briefingWriter: BriefingWriter(service: nil), calendar: Sample.calendar, locale: locale)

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
    // Notion row 19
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
    let service = FakeLanguageService(briefing: "Plants, then Dishes.")
    let feed = NotificationFeed(coordinator: coordinator, scheduler: scheduler, briefingWriter: BriefingWriter(service: service), calendar: Sample.calendar, locale: locale)
    await feed.reschedule()

    try await repository.save(try Sample.task(2, "Dishes"))
    await coordinator.refresh()
    await feed.reschedule()

    let replacements = await scheduler.replacements
    let current = try #require(await coordinator.current)
    let briefings = Dictionary(uniqueKeysWithValues: mornings(of: current).map { ($0, "Plants, then Dishes.") })
    let expected = NotificationFeed.notifications(for: current, briefings: briefings, calendar: Sample.calendar, locale: locale)
    #expect(replacements.count == 2)
    #expect(replacements.last == expected)
    #expect(replacements.last != replacements.first)
    #expect(replacements.last?.filter { $0.step == nil }.map(\.body) == ["Plants, then Dishes.", "Plants, then Dishes."])
}

// MARK: The briefing of a morning

@Test func theMorningBriefingPromptListsTheDayNowWhatIsDoneTheTasksTheBusyTimesAndTheOverdueSentence() async throws {
    // Notion row 16
    let workout = try Sample.task(1, "Workout", cadence: .every(1, .day))
    let stairs = try Sample.task(2, "Clean the stairs", cadence: .every(1, .day))
    let vacuum = try Sample.task(3, "Vacuum")
    let repository = FakeRepository(tasks: [workout, stairs, vacuum])
    try await repository.complete(try Sample.done(vacuum, day: 2))
    let meeting = CalendarEvent(interval: DateInterval(start: try Sample.november(11, hour: 10), duration: 3600), title: "Review")
    let clock = try Sample.november(10, hour: 6)
    let coordinator = SchedulerCoordinator(
        repository: repository,
        calendarSource: FakeCalendarSource(events: [meeting]),
        weatherSource: FakeWeatherSource(),
        healthSource: FakeHealthSource(),
        calendar: Sample.calendar,
        configuration: try .bundled()
    ) { clock }
    await coordinator.start()
    let planned = try #require(await coordinator.current)
    let morning = try #require(mornings(of: planned).last)

    let request = MorningBriefing.request(for: planned, dayOffset: 1, at: morning, calendar: Sample.calendar, locale: Locale(identifier: "en_GB"))

    let tomorrow = planned.week.days[1].plan.undone
    func time(_ title: String) throws -> String {
        let item = try #require(tomorrow.first { $0.taskID == (title == "Workout" ? workout.id : stairs.id) })
        return item.interval.start.formatted(PresentationContext(now: clock, calendar: Sample.calendar, locale: Locale(identifier: "en_GB")).timeStyle)
    }
    let lines = request.prompt().split(separator: "\n").map(String.init)
    #expect(lines.prefix(3) == ["Wednesday 11 November", "NOW: 7:00", "DONE: none"])
    #expect(lines.contains("\(try time("Workout")) Workout"))
    #expect(lines.contains("\(try time("Clean the stairs")) Clean the stairs"))
    #expect(lines.contains("Busy from 10:00 to 11:00"))
    #expect(lines.last == "Vacuum is a good one for today.")
}
