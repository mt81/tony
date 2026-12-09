import Foundation

public enum RefreshTrigger: String, Sendable, Codable {
    case appRefresh
    case health
}

public enum RefreshSchedule {
    private static let interval: TimeInterval = 2.5 * 3600

    /// The next 3:00 when it comes within 2.5 hours, otherwise 2.5 hours from now.
    public static func nextRun(after now: Date, calendar: Calendar) -> Date {
        let later = now.addingTimeInterval(interval)
        let threeOClock = calendar.nextDate(after: now, matching: DateComponents(hour: 3), matchingPolicy: .nextTime)
        return threeOClock.map { min($0, later) } ?? later
    }
}
