import Foundation
import TonyAdapters
import TonyCore
import TonyLog
import TonyPresentation

extension Subject {
    static let refresh = Subject(rawValue: "refresh")
}

/// What logging keeps alive: its subscriptions, and the recording the debug screens read.
struct AppLog {
    let subscriptions: [Subscription]
    let recording: RecordingDestination
}

enum AppLogging {
    static func start() -> AppLog {
        let subjects: Set<Subject> = [.plan, .notifications, .refresh, .model]
        let levels: Set<Level> = [.debug, .info, .error]
        var subscriptions = [Logger.shared.subscribe(ConsoleDestination(levels: levels), to: subjects)]
        var past: [Entry] = []
        if let file = SharedLog.url(of: "app") {
            let destination = FileDestination(url: file, levels: levels, capacity: 2000)
            past = destination.entries()
            subscriptions.append(Logger.shared.subscribe(destination, to: subjects))
        }
        let recording = RecordingDestination(levels: levels, capacity: 1000, entries: past)
        subscriptions.append(Logger.shared.subscribe(recording, to: subjects))
        return AppLog(subscriptions: subscriptions, recording: recording)
    }
}
