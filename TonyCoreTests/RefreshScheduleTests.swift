import Foundation
import Testing
@testable import TonyCore

private func utc(_ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
    try Fixtures.november(day, hour: hour, minute: minute)
}

/// The next 3:00 when it is within 2.5 hours, otherwise 2.5 hours from now.
@Test(arguments: [
    (now: (10, 1, 0), expected: (10, 3, 0)),
    (now: (10, 2, 0), expected: (10, 3, 0)),
    (now: (10, 8, 0), expected: (10, 10, 30)),
    (now: (10, 23, 0), expected: (11, 1, 30)),
])
func theNextRunIsThreeOClockWhenItIsNear(now: (Int, Int, Int), expected: (Int, Int, Int)) throws {
    let next = RefreshSchedule.nextRun(after: try utc(now.0, now.1, now.2), calendar: Fixtures.calendar)

    #expect(next == (try utc(expected.0, expected.1, expected.2)))
}

@Test(arguments: [
    (now: (10, 22, 30), expected: (11, 1, 0)),
    (now: (10, 23, 30), expected: (11, 2, 0)),
    (now: (10, 23, 59), expected: (11, 2, 29)),
    (now: (11, 0, 30), expected: (11, 3, 0)),
])
func theNextRunCrossesMidnight(now: (Int, Int, Int), expected: (Int, Int, Int)) throws {
    let next = RefreshSchedule.nextRun(after: try utc(now.0, now.1, now.2), calendar: Fixtures.calendar)

    #expect(next == (try utc(expected.0, expected.1, expected.2)))
}

private let paris: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Paris") ?? .gmt
    return calendar
}()

private func parisInstant(_ string: String) throws -> Date {
    try #require(ISO8601DateFormatter().date(from: string))
}

/// Paris: clocks go forward on 29 March 2026 (2:00 becomes 3:00) and back on 25 October 2026 (3:00 becomes 2:00).
@Test(arguments: [
    // 0:30 CET: 3:00 CEST is 1.5 hours away, not 2.5.
    (now: "2026-03-28T23:30:00Z", expected: "2026-03-29T01:00:00Z"),
    // 0:30 CEST: 3:00 CET is 3.5 hours away.
    (now: "2026-10-24T22:30:00Z", expected: "2026-10-25T01:00:00Z"),
    // 2:30 CEST, the first one: 3:00 CET is 1.5 hours away.
    (now: "2026-10-25T00:30:00Z", expected: "2026-10-25T02:00:00Z"),
])
func theNextRunFollowsTheClockAcrossADaylightSavingChange(now: String, expected: String) throws {
    let next = RefreshSchedule.nextRun(after: try parisInstant(now), calendar: paris)

    #expect(next == (try parisInstant(expected)))
}

/// The spec says "the next 3:00", not whether the minute 3:00 itself already counts as past.
@Test(.tags(.toVerify)) func atThreeOClockTheNextRunIsTwoAndAHalfHoursLater() throws {
    let next = RefreshSchedule.nextRun(after: try utc(10, 3), calendar: Fixtures.calendar)

    #expect(next == (try utc(10, 5, 30)))
}
