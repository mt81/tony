import Foundation
import MemberwiseInit

// Data models of Tony's own components.

@MemberwiseInit(.public)
public struct ChipDataModel: Hashable, Sendable {
    public enum Style: Sendable, CaseIterable {
        case neutral
        case selected
        case accent
        case warning
    }

    public var title: String
    public var style: Style = .neutral
}

@MemberwiseInit(.public)
public struct TaskRowDataModel: Identifiable {
    public var id: UUID
    /// The task's emoji.
    public var icon: String
    public var title: String
    public var subtitle: String
    public var status: ChipDataModel
    /// Draws the icon in the neglected mood.
    public var isNeglected: Bool
    public var accessibilityIdentifier: String
    public var open: any Executable<Void>
    /// Counts the task done now.
    public var done: ButtonDataModel
    public var delete: ButtonDataModel
}

/// One entry of the Today timeline.
public enum TimelineItemDataModel: Equatable {
    @MemberwiseInit(.public)
    public struct TaskItem: Equatable {
        public var icon: String
        /// Nil for a task whose planned time has passed: it waits just before now.
        public var time: String?
        public var title: String
        public var reason: String
        public var actions: [ButtonDataModel] = []
        /// Marks the item as done; its title is the VoiceOver label.
        public var check: ButtonDataModel
        /// Draws the marker and the reason in the neglected mood.
        public var isNeglected: Bool = false
        /// Set on the task to do now: shown in the accent colour in place of the time, with an accent marker.
        public var now: String? = nil
        public var accessibilityIdentifier: String? = nil
        /// What a drag carries; nil when the item cannot be moved.
        public var dragID: String? = nil
        /// Accessibility actions that move the item to the nearest free slot before or after it.
        public var moveEarlier: ButtonDataModel? = nil
        public var moveLater: ButtonDataModel? = nil
    }

    /// A step done or a meeting over, dimmed with a checkmark.
    @MemberwiseInit(.public)
    public struct PastItem: Equatable {
        public var time: String
        public var title: String
        /// The title and that it is done or over.
        public var accessibilityLabel: String
    }

    /// A question Tony asks in the timeline, at its time: one button and a ✕.
    @MemberwiseInit(.public)
    public struct Question: Equatable {
        public var text: String
        public var answer: ButtonDataModel
        public var close: ButtonDataModel
    }

    case past(PastItem)
    case now(text: String)
    case question(Question)
    case task(TaskItem, isLast: Bool)
    case meetings(time: String, title: String, detail: String)
    /// Debug builds: the forecast charge at a time.
    case charge(time: String, value: String)
    /// A later day: the day as its time and its tasks as its title.
    case day(time: String, title: String, isLast: Bool)
}

@MemberwiseInit(.public)
public struct TileDataModel: Hashable, Sendable {
    /// The Figma area colours a tile can take.
    public enum Colour: Hashable, Sendable, CaseIterable {
        case yellow, green, blue, orange, teal, indigo
    }

    public var icon: String
    public var title: String
    public var detail: String
    public var colour: Colour
    public var isNeglected: Bool = false
}

@MemberwiseInit(.public)
public struct StatDataModel: Hashable, Sendable {
    public var value: String
    public var label: String
}

@MemberwiseInit(.public)
public struct AreaRowDataModel: Hashable, Sendable {
    public var name: String
    /// From 0 to 1.
    public var progress: Double
    public var status: String
}

extension TaskRowDataModel: Equatable {
    public static func == (lhs: TaskRowDataModel, rhs: TaskRowDataModel) -> Bool {
        lhs.id == rhs.id
            && lhs.icon == rhs.icon
            && lhs.title == rhs.title
            && lhs.subtitle == rhs.subtitle
            && lhs.status == rhs.status
            && lhs.isNeglected == rhs.isNeglected
            && lhs.accessibilityIdentifier == rhs.accessibilityIdentifier
            && lhs.done == rhs.done
            && lhs.delete == rhs.delete
            && lhs.open.isEqual(to: rhs.open)
    }
}

/// A form row that opens a page: an icon, what it sets, and its value.
@MemberwiseInit(.public)
public struct DetailRowDataModel: Hashable, Sendable {
    /// An SF Symbol.
    public var systemImage: String
    public var title: String
    public var value: String
    public var accessibilityIdentifier: String? = nil
}

/// A box to type a sentence in, with a button that sends it.
@MemberwiseInit(.public)
public struct ComposerDataModel: Equatable {
    public var text: TextFieldDataModel
    /// Disabled while there is nothing to send.
    public var send: ButtonDataModel
    /// The sentence was sent and its answer has not come back.
    public var isSending: Bool
}

/// Yesterday's tasks that were not checked off, to tick, and the button that plans today.
@MemberwiseInit(.public)
public struct YesterdayCardDataModel: Equatable {
    public var title: String
    public var text: String
    public var items: [ToggleDataModel]
    public var plan: ButtonDataModel
}

/// Where calendar access stands, and the button that asks for it, if any.
@MemberwiseInit(.public)
public struct CalendarCardDataModel: Equatable {
    public var title: String
    public var text: String
    public var textAccessibilityIdentifier: String? = nil
    public var allow: ButtonDataModel?
}

/// A large drawing that says what a screen is about.
public enum Illustration: Sendable, CaseIterable {
    case tony
}

/// A toolbar button that opens a menu; a checked item shows a checkmark.
@MemberwiseInit(.public)
public struct MenuDataModel: Equatable {
    @MemberwiseInit(.public)
    public struct Item: Equatable {
        public var button: ButtonDataModel
        public var isChecked: Bool = false
    }

    /// The VoiceOver label of the button.
    public var title: String
    public var systemImage: String
    public var items: [Item]
    public var accessibilityIdentifier: String? = nil
}

/// A line that says what is on, with a button that undoes it.
@MemberwiseInit(.public)
public struct NoticeLineDataModel: Equatable {
    public var text: String
    public var undo: ButtonDataModel
}

/// Where a dragged item can be dropped: the action takes what the drag carries.
@MemberwiseInit(.public)
public struct DropDataModel {
    public var action: any Executable<String>
}

extension DropDataModel: Equatable {
    public static func == (lhs: DropDataModel, rhs: DropDataModel) -> Bool {
        lhs.action.isEqual(to: rhs.action)
    }
}

/// The floating + when it opens a menu of ways to add.
@MemberwiseInit(.public)
public struct FloatingMenuDataModel: Equatable {
    /// The VoiceOver label of the +.
    public var title: String
    public var systemImage: String
    public var items: [ButtonDataModel]
    public var accessibilityIdentifier: String? = nil
}

/// A task to pick from a list: icon, name, cadence line and a chip, the whole row a button.
@MemberwiseInit(.public)
public struct TaskPickRowDataModel: Identifiable, Equatable {
    public var id: UUID
    public var icon: String
    public var title: String
    public var subtitle: String
    public var chip: ChipDataModel?
    /// Its title is the row's VoiceOver label.
    public var pick: ButtonDataModel
}

@MemberwiseInit(.public)
public struct TaskPickSectionDataModel: Identifiable, Equatable {
    public var id: String
    public var title: String
    public var rows: [TaskPickRowDataModel]
}

/// The sheet that adds an existing task to today: a search field and the tasks, by section.
@MemberwiseInit(.public)
public struct AddToTodayDataModel: Equatable {
    public var title: String
    public var search: TextFieldDataModel
    public var sections: [TaskPickSectionDataModel]
    public var close: ButtonDataModel
}
