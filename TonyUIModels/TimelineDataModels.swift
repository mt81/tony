import Foundation

// Data models of the timeline: sections (cards) holding calendar events and tasks.

/// A colour in sRGB, each part from 0 to 1.
public struct RGBColour: Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }
}

public struct TimelineDataModel: Equatable, Sendable {
    public var sections: [TimelineSectionDataModel]

    public init(sections: [TimelineSectionDataModel]) {
        self.sections = sections
    }
}

/// One card of the timeline: its rail colour, its header and its items, top to bottom.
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

    public init(id: String, railColour: RGBColour, header: Header, items: [TimelineItemDataModel]) {
        self.id = id
        self.railColour = railColour
        self.header = header
        self.items = items
    }
}

public enum TimelineItemDataModel: Equatable, Identifiable, Sendable {
    case event(Event)
    case task(Task)

    public struct Event: Equatable, Sendable {
        public var id: String
        public var title: String
        public var time: String
        public var colour: RGBColour

        public init(id: String, title: String, time: String, colour: RGBColour) {
            self.id = id
            self.title = title
            self.time = time
            self.colour = colour
        }
    }

    public struct Task: Equatable, Sendable {
        public var id: String
        public var title: String
        public var detail: String?
        public var colour: RGBColour

        public init(id: String, title: String, detail: String?, colour: RGBColour) {
            self.id = id
            self.title = title
            self.detail = detail
            self.colour = colour
        }
    }

    public var id: String {
        switch self {
        case .event(let event): event.id
        case .task(let task): task.id
        }
    }
}
