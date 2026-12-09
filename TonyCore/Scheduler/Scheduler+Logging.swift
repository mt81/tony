import Foundation
import TonyLog

extension Scheduler {
    /// What the scheduler decided, and why.
    static func log(_ message: @autoclosure () -> String) {
        Logger.shared.log(.info, [.plan], message())
    }

    static func time(_ date: Date, in board: Board) -> String {
        var style = Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Locale(identifier: "en_GB"))
        style.timeZone = board.input.calendar.timeZone
        return date.formatted(style)
    }
}
