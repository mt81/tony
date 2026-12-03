import os

public struct ConsoleDestination: LogDestination {
    public let levels: Set<Level>

    public init(levels: Set<Level>) {
        self.levels = levels
    }

    public func receive(_ entry: Entry) {
        let category = entry.subjects.map(\.rawValue).sorted().joined(separator: ",")
        let logger = os.Logger(subsystem: "net.matteougolini.tony", category: category)
        switch entry.level {
        case .debug: logger.debug("\(entry.message, privacy: .private)")
        case .info: logger.info("\(entry.message, privacy: .public)")
        case .error: logger.error("\(entry.message, privacy: .public)")
        }
    }
}
