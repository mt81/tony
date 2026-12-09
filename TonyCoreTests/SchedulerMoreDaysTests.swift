import Foundation
import Testing
@testable import TonyCore

// Days are days of November 2026; a setup starts on Saturday 7 at 8:00, and the coordinator reads 28 days.

private func busyDays(from first: Int, to last: Int) throws -> [CalendarEvent] {
    try (first...last).map { CalendarEvent(interval: try Fixtures.busyDay($0)) }
}

@Test func aNewSetThatFitsNoDayReadButFitsALaterWeekIsPlacedOnTheFirstDayThatFits() async throws {
    // Sheet row 12
    let task = try Fixtures.task(1, "Plants", cadence: .every(1, .day))
    // Days 0 to 11 are taken: Thursday 19, day 12, is the first that fits.
    let setup = try Setup(tasks: [task], events: try busyDays(from: 7, to: 18))

    await setup.coordinator.start()

    #expect(try #require(await setup.kept().first).day == (try Fixtures.november(19)))
    #expect(try await setup.current().contexts.count == 28)
}

@Test func aTaskPlacedBeyondTheFirstSevenDaysIsPlacedAgainWhenAMeetingIsAddedOverIt() async throws {
    // Sheet row 205
    let chore = try Fixtures.task(1, "Chore")
    let placed = try #require(chore.schedulerSet(setID: UUID(), scheduledAt: try Fixtures.november(20, hour: 10)))
    let meeting = DateInterval(start: try Fixtures.november(20, hour: 9, minute: 30), end: try Fixtures.november(20, hour: 11))
    let setup = try Setup(tasks: [chore], list: [placed], events: [CalendarEvent(interval: meeting)])

    await setup.coordinator.start()

    let moved = try #require(await setup.kept().first)
    #expect(moved.scheduledAt != placed.scheduledAt)
    #expect(!moved.interval.overlaps(meeting))
}
