import Foundation

// Stubs so the tests compile; the implementation replaces them.

public struct Subject: RawRepresentable, Hashable, Sendable, Codable {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
}

public enum Level: String, Sendable, Codable { case debug, info, error }

public struct Entry: Sendable, Codable, Equatable {
    public var date: Date
    public var level: Level
    public var subjects: Set<Subject>
    public var message: String
}

public protocol LogDestination: Sendable {
    var levels: Set<Level> { get }
    func receive(_ entry: Entry)
}

public final class Subscription: Sendable {}

public final class Logger: Sendable {
    public static let shared = Logger()
    public init() {}
    public func log(_ level: Level, _ subjects: Set<Subject>, _ message: @autoclosure () -> String) {}
    public func subscribe(_ destination: any LogDestination, to subjects: Set<Subject>) -> Subscription { Subscription() }
}

public final class RecordingDestination: LogDestination {
    public let levels: Set<Level>
    public init(levels: Set<Level>, capacity: Int) { self.levels = levels }
    public var entries: [Entry] { [] }
    public func receive(_ entry: Entry) {}
}

public final class FileDestination: LogDestination {
    public let levels: Set<Level>
    public init(url: URL, levels: Set<Level>, capacity: Int) { self.levels = levels }
    public func entries() -> [Entry] { [] }
    public func receive(_ entry: Entry) {}
}
