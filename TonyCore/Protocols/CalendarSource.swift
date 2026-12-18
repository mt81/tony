import Foundation

/// The user's calendars, as far as planning and the timeline need them: when the user is busy, and the events' titles,
/// never their place or people (D15). Access is asked through the calendar's `PermissionProvider`.
public protocol CalendarSource: Sendable {
    /// The events that touch the interval, across all calendars. Empty when access is not granted.
    func events(in interval: DateInterval) async throws -> [CalendarEvent]
    /// Yields each time the calendars change.
    func changes() -> AsyncStream<Void>
}

extension CalendarSource {
    /// Busy time inside the interval, in start order.
    public func busyIntervals(in interval: DateInterval) async throws -> [DateInterval] {
        try await events(in: interval).busyIntervals(in: interval)
    }
}

/// The few facts read from a calendar event: its time, status, title and calendar colour. It has no place or people.
public struct CalendarEvent: Codable, Sendable, Hashable {
    public enum ShowsAs: String, Codable, Sendable, CaseIterable {
        case busy
        case tentative
        case unavailable
        case free
    }

    public var interval: DateInterval
    /// Shown in the timeline; empty when the event has none.
    public var title: String = ""
    public var isAllDay: Bool = false
    public var showsAs: ShowsAs = .busy
    public var isCancelled: Bool = false
    /// The user declined the invitation.
    public var isDeclined: Bool = false
    /// The colour of the event's calendar; nil when it has none.
    public var calendarColour: Colour? = nil

    public init(
        interval: DateInterval,
        title: String = "",
        isAllDay: Bool = false,
        showsAs: ShowsAs = .busy,
        isCancelled: Bool = false,
        isDeclined: Bool = false,
        calendarColour: Colour? = nil
    ) {
        self.interval = interval
        self.title = title
        self.isAllDay = isAllDay
        self.showsAs = showsAs
        self.isCancelled = isCancelled
        self.isDeclined = isDeclined
        self.calendarColour = calendarColour
    }

    /// A colour in sRGB, each part from 0 to 1.
    public struct Colour: Codable, Sendable, Hashable {
        public var red: Double
        public var green: Double
        public var blue: Double

        public init(red: Double, green: Double, blue: Double) {
            self.red = red
            self.green = green
            self.blue = blue
        }
    }

    /// Timed events the user has not declined count as busy, tentative ones included.
    /// All-day events would block the whole day, so they do not.
    public var isBusy: Bool {
        !isAllDay && !isCancelled && !isDeclined && showsAs != .free
    }
}

extension Sequence<CalendarEvent> {
    /// The busy time of these events inside the interval, in start order.
    public func busyIntervals(in interval: DateInterval) -> [DateInterval] {
        busyEvents(in: interval).map(\.interval)
    }

    /// The busy events, cut to the interval, in start order.
    func busyEvents(in interval: DateInterval) -> [CalendarEvent] {
        filter(\.isBusy)
            .compactMap { event in
                event.interval.intersection(with: interval).flatMap { cut in
                    guard cut.duration > 0 else { return nil }
                    var event = event
                    event.interval = cut
                    return event
                }
            }
            .sorted { ($0.interval.start, $0.title) < ($1.interval.start, $1.title) }
    }
}
