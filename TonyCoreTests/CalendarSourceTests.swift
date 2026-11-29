import Foundation
import Testing
@testable import TonyCore

/// Answers from a fixed list of events, with the same busy rules as the real adapter.
final class FakeCalendarSource: CalendarSource, @unchecked Sendable {
    // Guarded by the lock.
    private let lock = NSLock()
    private let access: PermissionStatus
    private var events: [CalendarEvent]
    private var continuations: [AsyncStream<Void>.Continuation] = []

    init(events: [CalendarEvent] = [], access: PermissionStatus = .granted) {
        self.events = events
        self.access = access
    }

    func events(in interval: DateInterval) -> [CalendarEvent] {
        lock.withLock { access == .granted ? events.filter { $0.interval.end > interval.start && $0.interval.start < interval.end } : [] }
    }

    func changes() -> AsyncStream<Void> {
        AsyncStream { continuation in
            lock.withLock { continuations.append(continuation) }
        }
    }

    func replaceEvents(_ newEvents: [CalendarEvent]) {
        let waiting = lock.withLock {
            events = newEvents
            return continuations
        }
        waiting.forEach { $0.yield() }
    }
}

private func event(
    _ startHour: Int,
    _ startMinute: Int = 0,
    minutes: Double = 60,
    day: Int = 2,
    isAllDay: Bool = false,
    showsAs: CalendarEvent.ShowsAs = .busy,
    isCancelled: Bool = false,
    isDeclined: Bool = false
) throws -> CalendarEvent {
    CalendarEvent(
        interval: DateInterval(start: try Fixtures.november(day, hour: startHour, minute: startMinute), duration: minutes * 60),
        isAllDay: isAllDay,
        showsAs: showsAs,
        isCancelled: isCancelled,
        isDeclined: isDeclined
    )
}

private func monday() throws -> DateInterval {
    DateInterval(start: try Fixtures.november(2), end: try Fixtures.november(3))
}

@Test(arguments: [
    (showsAs: CalendarEvent.ShowsAs.busy, isAllDay: false, isCancelled: false, isDeclined: false, isBusy: true),
    (showsAs: .tentative, isAllDay: false, isCancelled: false, isDeclined: false, isBusy: true),
    (showsAs: .unavailable, isAllDay: false, isCancelled: false, isDeclined: false, isBusy: true),
    (showsAs: .free, isAllDay: false, isCancelled: false, isDeclined: false, isBusy: false),
    (showsAs: .busy, isAllDay: true, isCancelled: false, isDeclined: false, isBusy: false),
    (showsAs: .busy, isAllDay: false, isCancelled: true, isDeclined: false, isBusy: false),
    (showsAs: .busy, isAllDay: false, isCancelled: false, isDeclined: true, isBusy: false),
])
func onlyTimedEventsTheUserKeepsAreBusy(showsAs: CalendarEvent.ShowsAs, isAllDay: Bool, isCancelled: Bool, isDeclined: Bool, isBusy: Bool) throws {
    let event = try event(10, isAllDay: isAllDay, showsAs: showsAs, isCancelled: isCancelled, isDeclined: isDeclined)

    #expect(event.isBusy == isBusy)
}

@Test func busyIntervalsAreClippedToTheDayAndSorted() async throws {
    let source = FakeCalendarSource(events: [
        try event(13, minutes: 30),
        try event(23, minutes: 120),
        try event(9, day: 3),
        try event(10, minutes: 20),
    ])

    let intervals = try await source.busyIntervals(in: try monday())

    #expect(intervals == [
        DateInterval(start: try Fixtures.november(2, hour: 10), duration: 20 * 60),
        DateInterval(start: try Fixtures.november(2, hour: 13), duration: 30 * 60),
        DateInterval(start: try Fixtures.november(2, hour: 23), end: try Fixtures.november(3)),
    ])
}

@Test func aFeedOfBusyTimesBecomesBusyBlocksInTheDay() async throws {
    let source = FakeCalendarSource(events: [
        try event(10, minutes: 20),
        try event(10, 20, minutes: 20),
        try event(10, 40, minutes: 20),
        try event(13, minutes: 30),
        try event(15, showsAs: .free),
        try event(0, minutes: 24 * 60, isAllDay: true),
    ])

    let context = try Fixtures.dayContext(day: 2, busyIntervals: try await source.busyIntervals(in: try monday()))
    let busyBlocks = context.blocks.filter { $0.availability == .busy }

    // Each event stays its own block.
    #expect(busyBlocks.map(\.interval) == [
        DateInterval(start: try Fixtures.november(2, hour: 10), duration: 20 * 60),
        DateInterval(start: try Fixtures.november(2, hour: 10, minute: 20), duration: 20 * 60),
        DateInterval(start: try Fixtures.november(2, hour: 10, minute: 40), duration: 20 * 60),
        DateInterval(start: try Fixtures.november(2, hour: 13), duration: 30 * 60),
    ])
    #expect(busyBlocks.map(\.eventCount) == [1, 1, 1, 1])
}

@Test(arguments: [PermissionStatus.notDetermined, .denied])
func withoutAccessNothingIsBusy(access: PermissionStatus) async throws {
    let source = FakeCalendarSource(events: [try event(10)], access: access)

    #expect(try await source.busyIntervals(in: try monday()).isEmpty)
}

@Test func aCalendarChangeIsAnnounced() async throws {
    let source = FakeCalendarSource()
    var changes = source.changes().makeAsyncIterator()

    source.replaceEvents([try event(10)])
    await changes.next()

    #expect(try await source.busyIntervals(in: try monday()).count == 1)
}
