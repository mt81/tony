import Foundation
import Observation
import TonyCore

/// The Today tab: the day's plan from the coordinator, its wording, and the task being added. Only `TodayStore` writes to it.
@MainActor
@Observable
final class TodayState {
    /// The model's wording of one plan. It is shown for as long as that plan is the one on screen.
    struct WordedBriefing: Sendable, Equatable {
        var plan: DayPlan
        var text: String
    }

    enum Failure: Sendable, Equatable {
        case answer
        case task
    }

    var planned: PlannedDay?
    var briefing: WordedBriefing?
    /// The name entered in the You tab; nil when there is none.
    var userName: String?
    /// Nil until it has been read.
    var calendarAccess: PermissionStatus?
    /// When the calendar question was last dismissed; nil when it never was.
    var calendarQuestionDismissed: Date?
    /// Nil until it has been read.
    var healthAccess: PermissionStatus?
    /// The health card was closed with its ✕, for good.
    var isHealthCardClosed = false
    var notificationsAccess: PermissionStatus?
    /// When the notifications question was last dismissed; nil when it never was.
    var notificationsQuestionDismissed: Date?
    var editor: TaskEditor.State?
    var failure: Failure?
    /// Yesterday's tasks ticked as done in the list, before today is planned.
    var ticked: Set<UUID> = []
    /// What is typed in the search of the sheet that adds an existing task; nil while the sheet is closed.
    var addingSearch: String?
    /// The task just added from that sheet, while Tony asks if it is already done.
    var addedTaskID: UUID?
}
