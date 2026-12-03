import Foundation
import TonyCore
import TonyLog

extension Subject {
    static let refresh = Subject(rawValue: "refresh")
}

enum AppLogging {
    static func start() -> [Subscription] {
        let subjects: Set<Subject> = [.plan, .notifications, .refresh]
        let levels: Set<Level> = [.debug, .info, .error]
        var subscriptions = [Logger.shared.subscribe(ConsoleDestination(levels: levels), to: subjects)]
        if let file = logFile() {
            subscriptions.append(Logger.shared.subscribe(FileDestination(url: file, levels: levels, capacity: 2000), to: subjects))
        }
        return subscriptions
    }

    private static func logFile() -> URL? {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: TonyCore.appGroupIdentifier) else { return nil }
        let directory = container.appending(path: "Logs", directoryHint: .isDirectory)
        guard (try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)) != nil else { return nil }
        return directory.appending(path: "tony.log")
    }
}
