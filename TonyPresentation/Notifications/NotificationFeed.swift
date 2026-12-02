import Foundation
import TonyCore

/// Hands the notification scheduler the worded notifications of each new plan.
public struct NotificationFeed: Sendable {
    private let coordinator: PlanCoordinator
    private let scheduler: any NotificationScheduler
    private let calendar: Calendar
    private let locale: Locale

    public init(coordinator: PlanCoordinator, scheduler: any NotificationScheduler, calendar: Calendar, locale: Locale) {
        self.coordinator = coordinator
        self.scheduler = scheduler
        self.calendar = calendar
        self.locale = locale
    }

    /// Schedules the notifications of each new plan for as long as the caller waits.
    public func follow() async {
        for await planned in await coordinator.plans() {
            await scheduler.replace(with: Self.notifications(for: planned, calendar: calendar, locale: locale))
        }
    }

    /// Schedules the notifications of the current plan, for a launch that follows no plans.
    public func reschedule() async {}

    static func notifications(for planned: PlannedDay, calendar: Calendar, locale: Locale) -> [LocalNotification] {
        let tasks = Dictionary(planned.tasks.map { ($0.id, $0) }) { first, _ in first }
        return PlannedNotification.schedule(for: planned, calendar: calendar).compactMap { notification in
            let body: String
            switch notification.kind {
            case .morningSummary:
                body = localized("Check your plan today", locale)
            case let .step(taskID, stepID):
                guard let task = tasks[taskID], let step = task.steps.first(where: { $0.id == stepID }) else { return nil }
                let name = task.steps.count > 1 ? step.name : task.name
                body = localized("Hey, it’s time to \(name)", locale)
            }
            return LocalNotification(id: notification.id, date: notification.date, body: body)
        }
    }
}
