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

/// The Figma area colours (`color/area/*`): a task keeps one, by its place in the list.
public enum AreaColour: Hashable, Sendable, CaseIterable {
    case yellow, green, blue, orange, teal, indigo
}

/// A calendar's own colour, in sRGB from 0 to 1.
@MemberwiseInit(.public)
public struct CalendarColour: Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
}

/// A question Tony asks, in the agenda or on the page: its text, the button that answers it, and Dismiss.
@MemberwiseInit(.public)
public struct QuestionDataModel: Equatable {
    public var text: String
    public var answer: ButtonDataModel
    public var dismiss: ButtonDataModel
}

/// One row of a day in the agenda.
public enum AgendaItemDataModel: Equatable {
    @MemberwiseInit(.public)
    public struct TaskItem: Equatable {
        public enum State: Hashable, Sendable {
            case planned
            /// The task to do now: the now line goes through it.
            case now
            /// A step that waits for the step before it to be done.
            case waiting
            case neglected
        }

        public var title: String
        /// Its time, with its forecast charge in debug builds; nil for a task whose time has passed and on a later day.
        public var time: String? = nil
        public var reason: String
        /// The colour of its ring.
        public var colour: AreaColour
        public var state: State = .planned
        /// Marks it done; nil on a later day. Its title is the VoiceOver label.
        public var check: ButtonDataModel? = nil
        public var actions: [ButtonDataModel] = []
        public var accessibilityIdentifier: String? = nil
        /// Accessibility actions that move the item to the nearest free slot before or after it.
        public var moveEarlier: ButtonDataModel? = nil
        public var moveLater: ButtonDataModel? = nil
        /// While another task is dragged: dropping it here swaps the two.
        public var swap: DropSpotDataModel? = nil
    }

    @MemberwiseInit(.public)
    public struct EventItem: Equatable {
        public var title: String
        /// Its start and end, with its forecast charge in debug builds.
        public var time: String
        /// Its calendar's colour; nil when the calendar has none.
        public var colour: CalendarColour?
        /// A meeting that is over is dimmed.
        public var isOver: Bool = false
        /// Its time, title and that it is over; nil while it is to come.
        public var accessibilityLabel: String? = nil
    }

    /// A step done.
    @MemberwiseInit(.public)
    public struct DoneItem: Equatable {
        public var title: String
        /// Its time, its title and that it is done.
        public var accessibilityLabel: String
    }

    case done(DoneItem)
    /// The now line, where no task is to do now; its text is for VoiceOver.
    case now(text: String)
    case task(TaskItem)
    case event(EventItem)
    /// A question Tony asks at its time.
    case question(QuestionDataModel)
    /// Debug builds: the forecast charge at a time with nothing planned.
    case charge(time: String, value: String)
    /// A later day with nothing on it.
    case nothingPlanned(title: String, detail: String)
    /// While a task is dragged, a place it can be dropped.
    case dropSpot(DropSpotDataModel)
}

/// A place a dragged task can be dropped: a green box in the agenda.
@MemberwiseInit(.public)
public struct DropSpotDataModel: Equatable {
    public var accessibilityIdentifier: String
    /// Moves the dragged task here.
    public var drop: any Executable<Void>

    public static func == (lhs: DropSpotDataModel, rhs: DropSpotDataModel) -> Bool {
        lhs.accessibilityIdentifier == rhs.accessibilityIdentifier && lhs.drop.isEqual(to: rhs.drop)
    }
}

/// The date on the left of a day in the agenda.
@MemberwiseInit(.public)
public struct AgendaDateDataModel: Hashable, Sendable {
    /// Short and in capitals: WED.
    public var weekday: String
    public var day: String
    public var accessibilityLabel: String
}

/// A later day of the agenda.
@MemberwiseInit(.public)
public struct AgendaDayDataModel: Identifiable, Equatable {
    public var id: String
    public var date: AgendaDateDataModel
    public var items: [AgendaItemDataModel]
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
