import Foundation
import MemberwiseInit

public enum HeaderState: String, Sendable, Hashable {
    case dayStart = "day_start"
    case completed
    case slipping
    case busyMorning = "busy_morning"
    case allDone = "all_done"
}

public enum HeaderLoad: String, Sendable, Hashable {
    case light
    case normal
    case full
}

/// What the model is asked to word for Today's header line, and the check of its answer.
@MemberwiseInit(.public)
public struct HeaderRequest: Sendable, Hashable {
    /// A task of today as the header reads it.
    @MemberwiseInit(.public)
    public struct Entry: Sendable, Hashable {
        public var title: String
        public var start: Date
        public var completedAt: Date?
    }

    public var instructions: String
    public var state: HeaderState
    public var load: HeaderLoad
    public var task: String?
    public var titlesToday: [String]

    public static func today(instructions: String, entries: [Entry], now: Date, calendar: Calendar) -> HeaderRequest {
        HeaderRequest(instructions: instructions, state: .dayStart, load: .light, task: nil, titlesToday: [])
    }

    public func prompt() -> String {
        ""
    }

    /// The line to show: the answer cut to its first 12 words; nil when it is rejected.
    public func line(from answer: String) -> String? {
        nil
    }
}
