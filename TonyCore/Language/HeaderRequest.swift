import Foundation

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
public struct HeaderRequest: Sendable, Hashable {
    /// A task of today as the header reads it.
    public struct Entry: Sendable, Hashable {
        public var title: String
        public var start: Date
        public var completedAt: Date?

        public init(title: String, start: Date, completedAt: Date?) {
            self.title = title
            self.start = start
            self.completedAt = completedAt
        }
    }

    public var instructions: String
    public var state: HeaderState
    public var load: HeaderLoad
    public var task: String?
    public var titlesToday: [String]

    public init(instructions: String, state: HeaderState, load: HeaderLoad, task: String?, titlesToday: [String]) {
        self.instructions = instructions
        self.state = state
        self.load = load
        self.task = task
        self.titlesToday = titlesToday
    }

    /// The header's request for today's tasks, done ones included, as of `now`. The states are checked in order.
    public static func today(instructions: String, entries: [Entry], now: Date, calendar: Calendar) -> HeaderRequest {
        let toDo = entries.filter { $0.completedAt == nil }
        let lastDone = entries.filter { $0.completedAt != nil }.max { ($0.completedAt ?? .distantPast) < ($1.completedAt ?? .distantPast) }
        return HeaderRequest(
            instructions: instructions,
            state: state(of: entries, toDo: toDo, now: now, calendar: calendar),
            load: toDo.count <= 2 ? .light : toDo.count <= 5 ? .normal : .full,
            task: lastDone?.title,
            titlesToday: entries.map(\.title)
        )
    }

    private static func state(of entries: [Entry], toDo: [Entry], now: Date, calendar: Calendar) -> HeaderState {
        if !entries.isEmpty, toDo.isEmpty {
            return .allDone
        }
        if entries.contains(where: { $0.completedAt.map { now.timeIntervalSince($0) <= 3600 } ?? false }) {
            return .completed
        }
        if toDo.contains(where: { $0.start < now }) {
            return .slipping
        }
        let isMorning = calendar.component(.hour, from: now) < 12
        if isMorning, entries.filter({ calendar.component(.hour, from: $0.start) < 12 }).count >= 3 {
            return .busyMorning
        }
        return .dayStart
    }

    public func prompt() -> String {
        "STATE: \(state.rawValue)\nLOAD: \(load.rawValue)\nTASK: \(task ?? "none")"
    }

    /// The line to show: the answer cut to its first 12 words; nil when it is rejected.
    public func line(from answer: String) -> String? {
        let words = answer.split(whereSeparator: \.isWhitespace).prefix(Self.maximumWords)
        let line = words.joined(separator: " ")
        guard !line.isEmpty else { return nil }
        let spoken = Self.tokens(of: line)
        let namesBannedWording = Self.banned.contains { Self.contains(spoken, tokens: Self.tokens(of: $0)) }
        let namesOtherTask = titlesToday.contains { title in
            let name = title.split(separator: "·").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? title
            return title != task && !name.isEmpty && Self.contains(spoken, tokens: Self.tokens(of: name))
        }
        return namesBannedWording || namesOtherTask ? nil : line
    }

    private static let maximumWords = 12

    private static let banned = [
        "should", "must", "still haven't", "behind", "overdue", "streak",
        "doit", "dois", "devrais", "il faut", "toujours pas", "en retard", "série"
    ]

    /// The words of the text, without case, accents or punctuation, so that "Série" and "serie" are one word.
    private static func tokens(of text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacing("\u{2019}", with: "'")
            .split { !($0.isLetter || $0.isNumber || $0 == "'") }
            .map(String.init)
    }

    private static func contains(_ spoken: [String], tokens: [String]) -> Bool {
        guard !tokens.isEmpty, spoken.count >= tokens.count else { return false }
        return (0...(spoken.count - tokens.count)).contains { Array(spoken[$0..<($0 + tokens.count)]) == tokens }
    }
}

extension HeaderRequest: WordingRequest {
    public func shown(_ answer: String) -> String? {
        line(from: answer)
    }
}
