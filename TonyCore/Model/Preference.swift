import Foundation

/// A structured fact learned from the user, for example `run.avoid = rain`.
public struct Preference: Codable, Sendable, Hashable {
    public var key: String
    public var value: String
    public var sourceSentence: String
    public var date: Date

    public init(key: String, value: String, sourceSentence: String, date: Date) {
        self.key = key
        self.value = value
        self.sourceSentence = sourceSentence
        self.date = date
    }
}

extension Preference {
    /// The key of the name the user goes by.
    public static let userNameKey = "user.name"
    /// When Today's calendar question was last dismissed; it asks again the next day.
    public static let calendarQuestionDismissedKey = "today.calendarQuestion.dismissed"
    /// Today's health card was closed with its ✕: it does not show again.
    public static let healthCardClosedKey = "today.healthCard.closed"
    /// When Today's notifications question was last dismissed; it asks again the next day.
    public static let notificationsQuestionDismissedKey = "today.notificationsQuestion.dismissed"

    /// A dismissed question stays hidden for the rest of the day it was dismissed.
    public static func isQuestionHidden(dismissedAt dismissed: Date?, now: Date, calendar: Calendar) -> Bool {
        guard let dismissed else { return false }
        return calendar.isDate(dismissed, inSameDayAs: now)
    }
}
