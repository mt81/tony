import Foundation
import MemberwiseInit

// Data models of the timeline: sections (cards) holding calendar events and tasks.

@MemberwiseInit(.public)
public struct TimelineDataModel: Equatable, Sendable {
    public var sections: [TimelineSectionDataModel]
}

/// One card of the timeline: its rail colour, its header and its items, top to bottom.
@MemberwiseInit(.public)
public struct TimelineSectionDataModel: Equatable, Identifiable, Sendable {
    public enum Rail: Sendable, CaseIterable {
        case overdue
        case today
        case upcoming
    }

    public enum Header: Equatable, Sendable {
        /// A day: its number and weekday, "11" and "WED".
        case day(number: String, weekday: String, accessibilityLabel: String)
        /// A titled section, such as tasks whose day has passed.
        case titled(title: String, subtitle: String?)
    }

    public var id: String
    public var rail: Rail
    public var header: Header
    public var items: [TimelineItemDataModel]
}

public enum TimelineItemDataModel: Equatable, Identifiable, Sendable {
    case event(Event)
    case task(Task)

    @MemberwiseInit(.public)
    public struct Event: Equatable, Sendable {
        public var id: String
        public var title: String
        public var time: String
        /// Nil when the calendar has no colour.
        public var colour: CalendarColour?
    }

    @MemberwiseInit(.public)
    public struct Task: Equatable, Sendable {
        public var id: String
        public var title: String
        public var detail: String?
        public var colour: AreaColour
    }

    public var id: String {
        switch self {
        case .event(let event): event.id
        case .task(let task): task.id
        }
    }
}
