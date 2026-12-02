#if DEBUG
import Foundation
import TonyCore

/// Debug builds only (spike S4): when the background refresh ran, to measure how often iOS lets it.
/// Its text is for developers, so it is in English and not in the String Catalog.
public struct RefreshLog: Sendable, Equatable, Codable {
    public struct Entry: Sendable, Equatable, Codable {
        public var date: Date
        public var trigger: RefreshTrigger
        public var duration: TimeInterval

        public init(date: Date, trigger: RefreshTrigger, duration: TimeInterval) {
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
        RefreshLog(entries: Array(([entry] + entries).prefix(Self.maximumCount)))
    }
}
#endif
