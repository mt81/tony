import Foundation

public enum Level: String, Codable, Sendable {
    case debug, info, error
}

public struct Entry: Sendable, Codable, Equatable {
    public let date: Date
    public let level: Level
    public let subjects: Set<Subject>
    public let message: String

    public init(date: Date, level: Level, subjects: Set<Subject>, message: String) {
        self.date = date
        self.level = level
        self.subjects = subjects
        self.message = message
    }
}
