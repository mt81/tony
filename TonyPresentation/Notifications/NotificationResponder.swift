import Foundation
import TonyCore

/// Answers an action chosen on a task notification, then rewrites the notifications and the widgets.
public struct NotificationResponder: Sendable {
    private let coordinator: SchedulerCoordinator
    private let feed: NotificationFeed
    private let reloadWidgets: @Sendable () -> Void

    public init(coordinator: SchedulerCoordinator, feed: NotificationFeed, reloadWidgets: @escaping @Sendable () -> Void) {
        self.coordinator = coordinator
        self.feed = feed
        self.reloadWidgets = reloadWidgets
    }

    public func respond(to action: NotificationAction, stepID: UUID) async {
        // A launch from the notification starts with a coordinator that has no plan yet.
        await coordinator.start()
        var recorded = true
        if let planAction = action.planAction {
            if let item = await coordinator.current?.plan.undone.first(where: { $0.stepID == stepID }) {
                recorded = (try? await coordinator.record(planAction, on: item)) != nil
            }
            // Even when nothing was recorded, so the notification comes back and the user can answer again.
            await feed.reschedule()
        } else {
            await feed.remindLater(stepID: stepID)
        }
        if recorded {
            reloadWidgets()
        }
    }
}
