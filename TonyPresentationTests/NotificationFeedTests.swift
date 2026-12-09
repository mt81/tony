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

/// Words a day by naming its tasks, so that each morning has its own valid briefing; a day without tasks has a sentence of its own.
private struct NamingService: LanguageService {
    static func briefing(forPrompt prompt: String) -> String {
        let titles = prompt.split(separator: "\n").compactMap { $0.firstMatch(of: /^\d+:\d+ (.+)$/)?.1 }.map(String.init)
        return titles.isEmpty ? "Nothing needs you today." : "Start with \(titles.joined(separator: ", then "))."
    }

    func wording(instructions: String, prompt: String) async throws -> String { Self.briefing(forPrompt: prompt) }
    func taskReading(instructions: String, sentence: String) async throws -> TaskReading { throw CocoaError(.featureUnsupported) }
    func routine(instructions: String, description: String) async throws -> Routine { throw CocoaError(.featureUnsupported) }
}

/// The briefing each morning of the plan gets from `NamingService`.
private func briefings(of planned: PlannedDay, locale: Locale) -> [Date: String] {
    let start = Sample.calendar.startOfDay(for: planned.plannedAt)
    return Dictionary(uniqueKeysWithValues: mornings(of: planned).map { morning in
        let offset = Sample.calendar.dateComponents([.day], from: start, to: Sample.calendar.startOfDay(for: morning)).day ?? 0
        let request = MorningBriefing.request(for: planned, dayOffset: offset, at: morning, calendar: Sample.calendar, locale: locale)
        return (morning, NamingService.briefing(forPrompt: request.prompt()))
    })
}

/// Plants and Dishes done on the 10th, a day they come back every day, so that tomorrow has a plan of its own.
private func dayWithTomorrowsTasks(clock: Date, doneToday: [String] = ["Plants"]) async throws -> (FakeRepository, SchedulerCoordinator) {
    let repository = FakeRepository(tasks: [])
    for (index, name) in doneToday.enumerated() {
        let task = try Sample.task(index + 1, name, cadence: .every(1, .day))
        try await repository.save(task)
        try await repository.complete(try Sample.done(task, day: 10))
    }
    let coordinator = SchedulerCoordinator(
        repository: repository,
        calendarSource: FakeCalendarSource(events: []),
        weatherSource: FakeWeatherSource(),
        healthSource: FakeHealthSource(),
        calendar: Sample.calendar,
        configuration: try .bundled()
    ) { clock }
    await coordinator.start()
    return (repository, coordinator)
}

@Test func theFeedHandsTheSchedulerTheWordedNotificationsOfEachPublishedPlan() async throws {
    // Notion row 17
    let (coordinator, planned) = try await plannedDay(tasks: [try Sample.task(1, "Plants"), try Sample.task(2, "Dishes")])
    let scheduler = FakeNotificationScheduler()
    let locale = Locale(identifier: "en_GB")
    let writer = BriefingWriter(service: NamingService())
    let feed = NotificationFeed(coordinator: coordinator, scheduler: scheduler, briefingWriter: writer, calendar: Sample.calendar, locale: locale, now: { .now })

    let following = Task { await feed.follow() }
    try await scheduler.untilReplaced(1)
    let item = try #require(planned.plan.undone.first)
    try await coordinator.record(.done, on: item)
    try await scheduler.untilReplaced(2)
    following.cancel()

    let replacements = await scheduler.replacements
    let current = try #require(await coordinator.current)
    func expected(_ planned: PlannedDay) -> [LocalNotification] {
        NotificationFeed.notifications(for: planned, briefings: briefings(of: planned, locale: locale), calendar: Sample.calendar, locale: locale)
    }
    #expect(!expected(planned).isEmpty)
    #expect(replacements[0] == expected(planned))
    #expect(replacements[1] == expected(current))
    #expect(replacements[1] != replacements[0])
    #expect(replacements[0].filter { $0.step == nil }.map(\.body) == ["Start with Plants, then Dishes.", "Nothing needs you today."])
}

@Test(arguments: [("en", "Check your plan today"), ("fr", "Regarde ton plan du jour")])
func withoutAValidBriefingTheMorningNotificationSaysToCheckThePlan(language: String, expected: String) async throws {
    // Notion row 18
    let (coordinator, _) = try await plannedDay(tasks: [try Sample.task(1, "Plants")])
    let scheduler = FakeNotificationScheduler()
    let writer = BriefingWriter(service: FakeLanguageService())
    let feed = NotificationFeed(coordinator: coordinator, scheduler: scheduler, briefingWriter: writer, calendar: Sample.calendar, locale: Locale(identifier: language), now: { .now })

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
    let feed = NotificationFeed(coordinator: coordinator, scheduler: scheduler, briefingWriter: BriefingWriter(service: nil), calendar: Sample.calendar, locale: locale, now: { .now })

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
    let feed = NotificationFeed(coordinator: coordinator, scheduler: scheduler, briefingWriter: BriefingWriter(service: nil), calendar: Sample.calendar, locale: Locale(identifier: "en"), now: { .now })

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
    let feed = NotificationFeed(coordinator: coordinator, scheduler: scheduler, briefingWriter: BriefingWriter(service: nil), calendar: Sample.calendar, locale: locale, now: { .now })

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
    let clock = try Sample.november(10, hour: 6)
    let (repository, coordinator) = try await dayWithTomorrowsTasks(clock: clock)
    let scheduler = FakeNotificationScheduler()
    let locale = Locale(identifier: "en_GB")
    let feed = NotificationFeed(coordinator: coordinator, scheduler: scheduler, briefingWriter: BriefingWriter(service: NamingService()), calendar: Sample.calendar, locale: locale, now: { .now })
    await feed.reschedule()

    let dishes = try Sample.task(2, "Dishes", cadence: .every(1, .day))
    try await repository.save(dishes)
    try await repository.complete(try Sample.done(dishes, day: 10))
    await coordinator.refresh()
    await feed.reschedule()

    let replacements = await scheduler.replacements
    let current = try #require(await coordinator.current)
    let expected = NotificationFeed.notifications(for: current, briefings: briefings(of: current, locale: locale), calendar: Sample.calendar, locale: locale)
    #expect(replacements.count == 2)
    #expect(replacements.last == expected)
    #expect(replacements.first?.filter { $0.step == nil }.last?.body == "Start with Plants.")
    #expect(replacements.last?.filter { $0.step == nil }.last?.body == "Start with Plants, then Dishes.")
}

// MARK: The briefing of a morning

@Test func theMorningBriefingPromptListsTheDayNowWhatIsDoneTheTasksTheBusyTimesAndTheOverdueSentence() async throws {
    // Notion row 16
    let vacuum = try Sample.task(3, "Vacuum")
    let repository = FakeRepository(tasks: [try Sample.task(1, "Workout", cadence: .every(1, .day)), try Sample.task(2, "Clean the stairs", cadence: .every(1, .day)), vacuum])
    try await repository.complete(try Sample.done(vacuum, day: 2))
    // Today is all meetings, so everything is planned for tomorrow; the stand-up leaves Workout 7:30.
    let events = [
        CalendarEvent(interval: DateInterval(start: try Sample.november(10, hour: 0), end: try Sample.november(11, hour: 0)), title: "Offsite"),
        CalendarEvent(interval: DateInterval(start: try Sample.november(11, hour: 7), duration: 1800), title: "Stand-up")
    ]
    let clock = try Sample.november(10, hour: 6)
    let coordinator = SchedulerCoordinator(
        repository: repository,
        calendarSource: FakeCalendarSource(events: events),
        weatherSource: FakeWeatherSource(),
        healthSource: FakeHealthSource(),
        calendar: Sample.calendar,
        configuration: try .bundled()
    ) { clock }
    await coordinator.start()
    let planned = try #require(await coordinator.current)
    let morning = try #require(mornings(of: planned).last)

    let request = MorningBriefing.request(for: planned, dayOffset: 1, at: morning, calendar: Sample.calendar, locale: Locale(identifier: "en_GB"))

    #expect(request.prompt() == """
        Wednesday 11 November
        NOW: 7:00
        DONE: none
        7:30 Workout
        8:00 Clean the stairs
        8:30 Vacuum
        Busy from 7:00 to 7:30
        Vacuum is a good one for today.
        """)
}
