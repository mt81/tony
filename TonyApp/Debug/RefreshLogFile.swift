#if DEBUG
import Foundation
import TonyCore
import TonyPresentation

/// Debug builds only (spike S4): the refresh log, kept in a JSON file.
enum RefreshLogFile {
    private static var url: URL {
        URL.applicationSupportDirectory.appending(path: "refresh-log.json")
    }

    static func load() -> RefreshLog {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(RefreshLog.self, from: $0) } ?? RefreshLog()
    }

    static func record(trigger: RefreshTrigger, started: Date, duration: TimeInterval) {
        let log = load().appending(RefreshLog.Entry(date: started, trigger: trigger, duration: duration))
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(log).write(to: url, options: .atomic)
    }
}
#endif
