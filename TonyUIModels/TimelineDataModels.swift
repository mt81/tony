import Foundation
import MemberwiseInit

// Data models of the timeline: sections (cards) holding calendar events and tasks.

/// A colour in sRGB, each part from 0 to 1.
@MemberwiseInit(.public)
public struct RGBColour: Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
}

@MemberwiseInit(.public)
public struct TimelineDataModel: Equatable, Sendable {
    public var sections: [TimelineSectionDataModel]
}

/// One card of the timeline: its rail colour, its header and its items, top to bottom.
@MemberwiseInit(.public)
public struct TimelineSectionDataModel: Equatable, Identifiable, Sendable {
    public enum Header: Equatable, Sendable {
        /// A day: its number and weekday, "11" and "WED".
        case day(number: String, weekday: String, accessibilityLabel: String)
        /// A titled section, such as tasks whose day has passed.
        case titled(title: String, subtitle: String?)
    }

    public var id: String
    public var railColour: RGBColour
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
        public var colour: RGBColour
    }

    @MemberwiseInit(.public)
    public struct Task: Equatable, Sendable {
        public var id: String
        public var title: String
        public var detail: String?
        public var colour: RGBColour
    }

    public var id: String {
        switch self {
        case .event(let event): event.id
        case .task(let task): task.id
        }
    }
}
