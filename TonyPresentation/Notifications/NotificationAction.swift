import Foundation
import TonyCore

/// What a task notification offers without opening the app.
public enum NotificationAction: String, CaseIterable, Sendable {
    case doingItNow
    case remindMeLater
    case notToday

    public var planAction: PlanAction {
        switch self {
        case .doingItNow: .done
        case .remindMeLater: .later
        case .notToday: .notToday
        }
    }

    public func title(locale: Locale) -> String {
        switch self {
        case .doingItNow: localized("Doing it now", locale)
        case .remindMeLater: localized("Remind me later", locale)
        case .notToday: localized("Not today", locale)
        }
    }
}
