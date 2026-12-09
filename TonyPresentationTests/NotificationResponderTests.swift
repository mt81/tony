import Foundation
import Synchronization
import Testing
import TonyCore
@testable import TonyPresentation

private final class ReloadCounter: Sendable {
    private let count = Mutex(0)
    var reloads: Int { count.withLock { $0 } }
    func reload() { count.withLock { $0 += 1 } }
}

private struct Setup {
    let repository: FakeRepository
    let clock: TestClock
    let coordinator: SchedulerCoordinator
    let scheduler = FakeNotificationScheduler()
    let reloads = ReloadCounter()
    let responder: NotificationResponder

    init(tasks: [TonyTask], after: TimeInterval = 0) throws {
        let clock = TestClock(try Sample.november(10, hour: 6).addingTimeInterval(after))
        self.clock = clock
        repository = FakeRepository(tasks: tasks)
        coordinator = SchedulerCoordinator(
            repository: repository,
            calendarSource: FakeCalendarSource(events: []),
            weatherSource: FakeWeatherSource(),
            healthSource: FakeHealthSource(),
            calendar: Sample.calendar,
            configuration: try .bundled()
        ) { clock.now }
        let feed = NotificationFeed(coordinator: coordinator, scheduler: scheduler, briefingWriter: BriefingWriter(service: nil), calendar: Sample.calendar, locale: Locale(identifier: "en")) { clock.now }
        let counter = reloads
        responder = NotificationResponder(coordinator: coordinator, feed: feed) { counter.reload() }
    }

    /// The first step of today's plan; starts the coordinator, which a cold launch has not done.
    func firstItem() async throws -> DayPlan.Item {
        await coordinator.start()
        return try #require(await coordinator.current?.plan.undone.first)
    }

    func items() async throws -> [DayPlan.Item] {
        try #require(await coordinator.current).plan.undone
    }
}

private func tasks() throws -> [TonyTask] {
    [try Sample.task(1, "Plants"), try Sample.task(2, "Dishes")]
}

@Test func doingItNowRecordsTheStepDoneAndThePlanDropsIt() async throws {
    let setup = try Setup(tasks: try tasks())
    let item = try await setup.firstItem()

    await setup.responder.respond(to: .doingItNow, stepID: item.stepID)

    #expect(try await !setup.items().contains { $0.stepID == item.stepID })
}

@Test func remindMeLaterSchedulesTheSameNotificationHalfAnHourLaterAndKeepsTheTaskTime() async throws {
    // Sheet row 10
    let setup = try Setup(tasks: [try Sample.task(1, "Laundry")], after: 3 * 3600)
    let item = try await setup.firstItem()
    let listBefore = await setup.repository.schedulerTasks()

    await setup.responder.respond(to: .remindMeLater, stepID: item.stepID)

    let nineThirty = try Sample.november(10, hour: 9).addingTimeInterval(30 * 60)
    let reminded = try #require(await setup.scheduler.replacements.last?.first { $0.step?.stepID == item.stepID })
    #expect(reminded.date == nineThirty)
    #expect(try await setup.items().first { $0.stepID == item.stepID }?.interval.start == item.interval.start)
    #expect(await setup.repository.schedulerTasks() == listBefore)
}

@Test func notTodayTakesTheTaskOutOfToday() async throws {
    let setup = try Setup(tasks: try tasks())
    let item = try await setup.firstItem()

    await setup.responder.respond(to: .notToday, stepID: item.stepID)

    #expect(try await !setup.items().contains { $0.taskID == item.taskID })
}

@Test(arguments: NotificationAction.allCases)
func eachActionReschedulesAndReloadsTheWidgetsOnce(action: NotificationAction) async throws {
    let setup = try Setup(tasks: try tasks())
    let item = try await setup.firstItem()

    await setup.responder.respond(to: action, stepID: item.stepID)

    #expect(await setup.scheduler.replacements.count == 1)
    #expect(setup.reloads.reloads == 1)
}

@Test func aStepNoLongerInThePlanRecordsNothingButStillReschedules() async throws {
    let setup = try Setup(tasks: try tasks())
    _ = try await setup.firstItem()
    let before = try await setup.items()

    await setup.responder.respond(to: .doingItNow, stepID: try Sample.identifier(999))

    #expect(try await setup.items() == before)
    #expect(await setup.scheduler.replacements.count == 1)
    #expect(setup.reloads.reloads == 1)
}

@Test func respondsFromAColdCoordinator() async throws {
    let setup = try Setup(tasks: try tasks())
    let warm = try Setup(tasks: try tasks())
    let item = try await warm.firstItem()
    #expect(await setup.coordinator.current == nil)

    await setup.responder.respond(to: .doingItNow, stepID: item.stepID)

    #expect(try await !setup.items().contains { $0.stepID == item.stepID })
    #expect(await setup.scheduler.replacements.count == 1)
}

@Test func aStepPlannedForTomorrowIsAnsweredWhenTomorrowComesAndTheCoordinatorStartsAgain() async throws {
    // Review sheet row 40
    var plants = try Sample.task(1, "Plants")
    plants.schedule = .onceBetween(start: try Sample.november(11, hour: 0), end: nil)
    let setup = try Setup(tasks: [plants])
    await setup.coordinator.start()
    let tomorrow = try #require(await setup.coordinator.current?.week.days[1].plan.undone.first)
    setup.clock.set(tomorrow.interval.start.addingTimeInterval(5 * 60))

    await setup.responder.respond(to: .doingItNow, stepID: tomorrow.stepID)

    let log = await setup.repository.taskLog()
    #expect(log.contains { $0.subtaskID == tomorrow.stepID && $0.completedAt != nil })
}

@Test func aFailedRecordReschedulesButDoesNotReloadTheWidgets() async throws {
    let setup = try Setup(tasks: try tasks())
    let item = try await setup.firstItem()
    await setup.repository.setFailsOnSave(true)

    await setup.responder.respond(to: .doingItNow, stepID: item.stepID)

    #expect(try await setup.items().contains { $0.stepID == item.stepID })
    #expect(await setup.scheduler.replacements.count == 1)
    #expect(setup.reloads.reloads == 0)
}
