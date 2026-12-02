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

extension XCUIApplication {
    /// Scrolls the page up by a fifth of the screen, slowly enough that it stops where the finger lifts.
    func scrollUpAFifth() {
        let start = coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        let end = coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
    }
}
