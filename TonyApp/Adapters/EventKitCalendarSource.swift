import EventKit
import TonyCore

/// The user's calendars through EventKit, including feeds they subscribed to in the Calendar app.
actor EventKitCalendarSource: CalendarSource {
    private let store = EKEventStore()

    func events(in interval: DateInterval) -> [CalendarEvent] {
        guard EventKitCalendarPermission.currentStatus == .granted else { return [] }
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: nil)
        return store.events(matching: predicate).map(CalendarEvent.init)
    }

    nonisolated func changes() -> AsyncStream<Void> {
        AsyncStream { continuation in
            let listening = Task {
                for await _ in NotificationCenter.default.notifications(named: .EKEventStoreChanged).map({ _ in }) {
                    continuation.yield()
                }
            }
            continuation.onTermination = { _ in listening.cancel() }
        }
    }
}

extension CalendarEvent {
    /// Reads only the times, the status and the title of an event, never its place or people (D15).
    fileprivate init(_ event: EKEvent) {
        let showsAs: ShowsAs =
            switch event.availability {
            case .free: .free
            case .tentative: .tentative
            case .unavailable: .unavailable
            default: .busy
            }
        let ownAnswer = event.attendees?.first(where: \.isCurrentUser)?.participantStatus
        self.init(
            interval: DateInterval(start: event.startDate, end: max(event.endDate, event.startDate)),
            title: event.title ?? "",
            isAllDay: event.isAllDay,
            showsAs: showsAs,
            isCancelled: event.status == .canceled,
            isDeclined: ownAnswer == .declined
        )
    }
}
