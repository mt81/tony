import Foundation
import TonyAdapters
import TonyLog

extension Subject {
    static let refresh = Subject(rawValue: "refresh")
}

enum AppLogging {
    static func start() -> [Subscription] {
        let subjects: Set<Subject> = [.plan, .notifications, .refresh, .model]
        let levels: Set<Level> = [.debug, .info, .error]
        var subscriptions = [Logger.shared.subscribe(ConsoleDestination(levels: levels), to: subjects)]
        if let file = SharedLog.url {
            subscriptions.append(Logger.shared.subscribe(FileDestination(url: file, levels: levels, capacity: 2000), to: subjects))
        }
        return subscriptions
    }
}
