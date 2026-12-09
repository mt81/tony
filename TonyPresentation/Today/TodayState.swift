import Foundation
import Observation
import TonyCore

/// The Today tab: the day's plan from the coordinator, its wording, and the task being added. Only `TodayStore` writes to it.
@MainActor
@Observable
final class TodayState {
    enum Failure: Sendable, Equatable {
        case answer
        case task
        case refused(SchedulerRefusal)
    }

    var planned: PlannedDay?
    /// The model's header line for the latest request; nil while it is asked or when it gave none.
    var headerLine: String?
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
    /// What is typed in the search of the sheet that adds an existing task; nil while the sheet is closed.
    var addingSearch: String?
    /// The task just added from that sheet, while Tony asks if it is already done.
    var addedTaskID: UUID?
}
