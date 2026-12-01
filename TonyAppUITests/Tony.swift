import XCTest

/// A task the app starts with, made like a new task from the form.
enum SeededTask {
    case dueToday(String)
    case everyDays(Int, String)

    /// As the app's `-tasks` launch argument reads it.
    fileprivate var plist: String {
        switch self {
        case .dueToday(let name): #"{name = "\#(name)"; dueToday = YES;}"#
        case .everyDays(let days, let name): #"{name = "\#(name)"; everyDays = \#(days);}"#
        }
    }
}

extension XCUIApplication {
    /// The app in English. With `tasks`, it starts on a store in memory holding only those tasks, so the test needs no
    /// cleanup. `now` freezes its clock at that time today.
    static func tony(tasks: [SeededTask]? = nil, now: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)"]
        if let now {
            app.launchArguments += ["-now", now]
        }
        if let tasks {
            app.launchArguments += ["-tasks", "(" + tasks.map(\.plist).joined(separator: ", ") + ")"]
        }
        return app
    }
}
