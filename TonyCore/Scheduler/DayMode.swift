import Foundation

/// How the user changed a day. Turning it off brings back nothing it took off the day.
public enum DayMode: String, Codable, Sendable, Hashable, CaseIterable {
    /// Only the tasks with a deadline stay; the others go to the next days that fit.
    case skip
    /// Tasks are kept by score until half of the day's free time is full; the others go to the next days that fit.
    case lighter
}
