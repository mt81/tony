import Foundation
import Testing
@testable import TonyCore

// Days are days of November 2026; a setup starts on Saturday 7 at 8:00, and the coordinator reads 28 days.

private func busyDays(from first: Int, to last: Int) throws -> [CalendarEvent] {
    try (first...last).map { CalendarEvent(interval: try Fixtures.busyDay($0)) }
}

@Test func aNewSetThatFitsNoneOfTheFirstSevenDaysIsPlacedOnTheFirstDayThatFits() async throws {
    // Sheet row 12
    let task = try Fixtures.task(1, "Plants", cadence: .every(1, .day))
    // Days 0 to 15 are taken: Monday 23, day 16, is the first that fits.
    let setup = try Setup(tasks: [task], events: try busyDays(from: 7, to: 22))

    await setup.coordinator.start()

    #expect(try #require(await setup.kept().first).day == (try Fixtures.november(23)))
    #expect(try await setup.current().contexts.count == 28)
}

@Test func aTaskPlacedBeyondTheFirstSevenDaysIsPlacedAgainWhenAMeetingIsAddedOverIt() async throws {
    // Sheet row 205
    let chore = try Fixtures.task(1, "Chore")
    let placed = try #require(chore.schedulerSet(setID: UUID(), scheduledAt: try Fixtures.november(27, hour: 10)))
    let meeting = DateInterval(start: try Fixtures.november(27, hour: 9, minute: 30), end: try Fixtures.november(27, hour: 11))
    let setup = try Setup(tasks: [chore], list: [placed], events: [CalendarEvent(interval: meeting)])

    await setup.coordinator.start()

    // Day 20 is Friday 27, a workday at home: free from 7:00 to 9:00, at lunch 12:30 to 13:30 and from 17:00. The 30-minute chore
    // at 10:00 is covered: the latest start before is 8:30, 1.5 h earlier, and the first after is 12:30, 2.5 h later.
    let moved = try #require(await setup.kept().first)
    #expect(try moved.isAt(27, hour: 8, minute: 30))
}
