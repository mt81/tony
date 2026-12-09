import Foundation
import TonyCore
import TonyLog

/// Hands the notification scheduler the worded notifications of each new plan. The one owner of the scheduler, so plans reach it one at a time.
public actor NotificationFeed {
    private static let reminderDelay: TimeInterval = 30 * 60

    private let coordinator: SchedulerCoordinator
    private let scheduler: any NotificationScheduler
    private let briefingWriter: BriefingWriter
    private let calendar: Calendar
    private let locale: Locale
    private let now: @Sendable () -> Date
    private var scheduledPlanAt: Date?
    /// When each step's notification comes again, by step.
    private var reminders: [UUID: Date] = [:]
    private var replacing: Task<Void, Never>?

    public init(coordinator: SchedulerCoordinator, scheduler: any NotificationScheduler, briefingWriter: BriefingWriter, calendar: Calendar, locale: Locale, now: @escaping @Sendable () -> Date) {
        self.coordinator = coordinator
        self.scheduler = scheduler
        self.briefingWriter = briefingWriter
        self.calendar = calendar
        self.locale = locale
        self.now = now
    }

    /// Schedules the notifications of each new plan for as long as the caller waits.
    public func follow() async {
        for await planned in await coordinator.plans() {
            await schedule(planned)
        }
    }

    /// Schedules the notifications of the current plan, for a launch that follows no plans.
    public func reschedule() async {
        guard let planned = await coordinator.current else { return }
        await schedule(planned)
    }

    /// Schedules the step's notification again in half an hour; the step's time in the plan does not change.
    public func remindLater(stepID: UUID) async {
        reminders[stepID] = now().addingTimeInterval(Self.reminderDelay)
        await reschedule()
    }

    /// Waits for the replacement before it, which the system may take a while over, and skips a plan older than the last one
    /// scheduled, which would bring back notifications already answered.
    func schedule(_ planned: PlannedDay) async {
        let previous = replacing
        let replacement = Task {
            await previous?.value
            await replace(with: planned)
        }
        replacing = replacement
        await replacement.value
    }

    private func replace(with planned: PlannedDay) async {
        if let scheduledPlanAt, planned.plannedAt < scheduledPlanAt {
            Logger.shared.log(.debug, [.notifications], "plan skipped: older than the one scheduled")
            return
        }
        scheduledPlanAt = planned.plannedAt
        let undone = Set(planned.plan.undone.map(\.stepID))
        reminders = reminders.filter { $0.value > now() && undone.contains($0.key) }
        let briefings = await morningBriefings(of: planned)
        let notifications = Self.notifications(for: planned, briefings: briefings, reminders: reminders, calendar: calendar, locale: locale)
        for notification in notifications {
            Logger.shared.log(.debug, [.notifications], "scheduled \(notification.id) at \(notification.date.formatted(.iso8601)): \(notification.body)")
        }
        Logger.shared.log(.info, [.notifications], "scheduling \(notifications.count) notifications")
        await scheduler.replace(with: notifications)
    }

    /// The model's briefing of each morning, by the morning's notification time; a morning it gave none for is left out.
    private func morningBriefings(of planned: PlannedDay) async -> [Date: String] {
        let start = calendar.startOfDay(for: planned.plannedAt)
        var briefings: [Date: String] = [:]
        for notification in PlannedNotification.schedule(for: planned, calendar: calendar) where notification.kind == .morningSummary {
            let offset = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: notification.date)).day ?? 0
            let request = MorningBriefing.request(for: planned, dayOffset: offset, at: notification.date, calendar: calendar, locale: locale)
            briefings[notification.date] = await briefingWriter.wording(for: request)
        }
        return briefings
    }

    static func notifications(for planned: PlannedDay, briefings: [Date: String] = [:], reminders: [UUID: Date] = [:], calendar: Calendar, locale: Locale) -> [LocalNotification] {
        let tasks = Dictionary(planned.tasks.map { ($0.id, $0) }) { first, _ in first }
        let items = planned.week.days.prefix(2).flatMap(\.plan.undone)
        return PlannedNotification.schedule(for: planned, calendar: calendar).compactMap { notification in
            let body: String
            var step: DayPlan.Item?
            switch notification.kind {
            case .morningSummary:
                body = briefings[notification.date] ?? localized("Check your plan today", locale)
            case let .step(taskID, stepID):
                guard let task = tasks[taskID], let taskStep = task.steps.first(where: { $0.id == stepID }) else { return nil }
                step = items.first { $0.stepID == stepID && $0.interval.start == notification.date }
                let name = task.hasSeveralSteps ? taskStep.name : task.name
                body = localized("Hey, it’s time to \(name)", locale)
            }
            let date = step.flatMap { reminders[$0.stepID] } ?? notification.date
            return LocalNotification(id: notification.id, date: date, body: body, step: step)
        }
    }
}
