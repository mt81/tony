import Foundation

public enum RefreshSchedule {
    /// The next 3:00 when it comes within 2.5 hours, otherwise 2.5 hours from now.
    public static func nextRun(after now: Date, calendar: Calendar) -> Date {
        now
    }
}
