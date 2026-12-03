import Foundation
import Observation
import TonyCore

/// The You tab: the user's name, their usual week, and calendar access. Only `YouStore` writes to it.
@MainActor
@Observable
final class YouState {
    typealias DayKind = Routine.DayType

    /// What happened to the description of the week.
    enum Reading: Sendable, Equatable {
        case none
        case inProgress
        case filled
        case notUnderstood
    }

    enum TimeField: Sendable, Equatable {
        case workStart
        case workEnd
        case lunchStart
        case lunchEnd
        case wakeTime
        case bedtime
    }

    /// The form: a draft of the name and the routine, saved together.
    struct Editor: Sendable, Equatable {
        var name: String
        var routine: Routine
        /// The week in the user's own words, which the model reads into the form.
        var description = ""
        var reading = Reading.none

        var trimmedName: String {
            name.trimmingCharacters(in: .whitespacesAndNewlines)
        }

    }

    var name = ""
    var routine = Routine.standard
    /// Nil until it has been read.
    var calendarAccess: PermissionStatus?
    /// Nil until it has been read.
    var healthAccess: PermissionStatus?
    var editor: Editor?
    var hasFailed = false
}
