import Foundation
import TonyCore

/// Answers an action chosen on a task notification, then rewrites the notifications and the widgets.
public struct NotificationResponder: Sendable {
    private let coordinator: PlanCoordinator
    private let feed: NotificationFeed
    private let reloadWidgets: @Sendable () -> Void

    public init(coordinator: PlanCoordinator, feed: NotificationFeed, reloadWidgets: @escaping @Sendable () -> Void) {
        self.coordinator = coordinator
        self.feed = feed
        self.reloadWidgets = reloadWidgets
    }

    public func respond(to action: NotificationAction, stepID: UUID) async {
        // A launch from the notification starts with a coordinator that has no plan yet.
        await coordinator.start()
        if let item = await coordinator.current?.plan.items.first(where: { $0.stepID == stepID }) {
            try? await coordinator.record(action.planAction, on: item)
        }
        await feed.reschedule()
        reloadWidgets()
    }
}
