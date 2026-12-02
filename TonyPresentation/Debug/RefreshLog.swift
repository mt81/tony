#if DEBUG
import Foundation

/// Debug builds only (spike S4): when the background refresh ran, to measure how often iOS lets it.
/// Its text is for developers, so it is in English and not in the String Catalog.
public struct RefreshLog: Sendable, Equatable, Codable {
    public struct Entry: Sendable, Equatable, Codable {
        public enum Trigger: String, Sendable, Codable {
            case appRefresh
            case health
        }

        public var date: Date
        public var trigger: Trigger
        public var duration: TimeInterval

        public init(date: Date, trigger: Trigger, duration: TimeInterval) {
            self.date = date
            self.trigger = trigger
            self.duration = duration
        }
    }

    public static let maximumCount = 200

    /// Newest first.
    public private(set) var entries: [Entry]

    public init(entries: [Entry] = []) {
        self.entries = entries
    }

    public func appending(_ entry: Entry) -> RefreshLog {
        self
    }
}
#endif
