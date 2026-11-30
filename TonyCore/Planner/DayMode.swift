import Foundation

/// How the user changed today: it ends at midnight, and Undo restores the plan from before it.
public enum DayMode: String, Codable, Sendable, Hashable, CaseIterable {
    /// Only the tasks with a deadline stay; the others go to their cheapest later day.
    case skip
    /// Tasks are kept by score until half of the day's free time is full; the others go to their cheapest later day.
    case lighter
}
