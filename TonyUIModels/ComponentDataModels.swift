import Foundation

// Data models of Tony's own components.

public struct ChipDataModel: Hashable, Sendable {
    public enum Style: Sendable, CaseIterable {
        case neutral
        case selected
        case accent
        case warning
    }

    public var title: String
    public var style: Style = .neutral

    public init(title: String, style: Style = .neutral) {
        self.title = title
        self.style = style
    }
}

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

    public init(
        id: UUID,
        icon: String,
        title: String,
        subtitle: String,
        status: ChipDataModel,
        isNeglected: Bool,
        accessibilityIdentifier: String,
        open: any Executable<Void>,
        done: ButtonDataModel,
        delete: ButtonDataModel
    ) {
        self.id = id
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
        self.status = status
        self.isNeglected = isNeglected
        self.accessibilityIdentifier = accessibilityIdentifier
        self.open = open
        self.done = done
        self.delete = delete
    }
}

/// The Figma area colours (`color/area/*`): a task keeps one, by its place in the list.
public enum AreaColour: Hashable, Sendable, CaseIterable {
    case yellow, green, blue, orange, teal, indigo
}

/// A calendar's own colour, in sRGB from 0 to 1.
public struct CalendarColour: Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }
}

/// A question Tony asks, in the agenda or on the page: its text, the button that answers it, and Dismiss.
public struct QuestionDataModel: Equatable {
    public var text: String
    public var answer: ButtonDataModel
    public var dismiss: ButtonDataModel

    public init(text: String, answer: ButtonDataModel, dismiss: ButtonDataModel) {
        self.text = text
        self.answer = answer
        self.dismiss = dismiss
    }
}

/// One row of a day in the agenda.
public enum AgendaItemDataModel: Equatable {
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
        /// Its time, with its forecast charge in debug builds; nil for a task whose time has passed.
        public var time: String? = nil
        /// Its caption after the time: why an overdue task is suggested; nil for none.
        public var reason: String? = nil
        /// The colour of its ring.
        public var colour: AreaColour
        public var state: State = .planned
        /// Marks it done; nil on a later day. Its title is the VoiceOver label.
        public var check: ButtonDataModel? = nil
        public var actions: [ButtonDataModel] = []
        public var accessibilityIdentifier: String? = nil

        public init(
            title: String,
            time: String? = nil,
            reason: String? = nil,
            colour: AreaColour,
            state: State = .planned,
            check: ButtonDataModel? = nil,
            actions: [ButtonDataModel] = [],
            accessibilityIdentifier: String? = nil
        ) {
            self.title = title
            self.time = time
            self.reason = reason
            self.colour = colour
            self.state = state
            self.check = check
            self.actions = actions
            self.accessibilityIdentifier = accessibilityIdentifier
        }
    }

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

        public init(
            title: String,
            time: String,
            colour: CalendarColour?,
            isOver: Bool = false,
            accessibilityLabel: String? = nil
        ) {
            self.title = title
            self.time = time
            self.colour = colour
            self.isOver = isOver
            self.accessibilityLabel = accessibilityLabel
        }
    }

    /// A step done.
    public struct DoneItem: Equatable {
        public var title: String
        /// Its time, its title and that it is done.
        public var accessibilityLabel: String
        /// Takes the check back.
        public var uncheck: ButtonDataModel

        public init(title: String, accessibilityLabel: String, uncheck: ButtonDataModel) {
            self.title = title
            self.accessibilityLabel = accessibilityLabel
            self.uncheck = uncheck
        }
    }

    case done(DoneItem)
    /// The now line, where no task is to do now; its text is for VoiceOver.
    case now(text: String)
    case task(TaskItem)
    case event(EventItem)
    /// Debug builds: the forecast charge at a time with nothing planned.
    case charge(time: String, value: String)
    /// A later day with nothing on it.
    case nothingPlanned(title: String, detail: String)
}

/// The date on the left of a day in the agenda.
public struct AgendaDateDataModel: Hashable, Sendable {
    /// Short and in capitals: WED.
    public var weekday: String
    public var day: String
    public var accessibilityLabel: String

    public init(weekday: String, day: String, accessibilityLabel: String) {
        self.weekday = weekday
        self.day = day
        self.accessibilityLabel = accessibilityLabel
    }
}

public struct StatDataModel: Hashable, Sendable {
    public var value: String
    public var label: String

    public init(value: String, label: String) {
        self.value = value
        self.label = label
    }
}

public struct AreaRowDataModel: Hashable, Sendable {
    public var name: String
    /// From 0 to 1.
    public var progress: Double
    public var status: String

    public init(name: String, progress: Double, status: String) {
        self.name = name
        self.progress = progress
        self.status = status
    }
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

/// A box to type a sentence in, with a button that sends it.
public struct ComposerDataModel: Equatable {
    public var text: TextFieldDataModel
    /// Disabled while there is nothing to send.
    public var send: ButtonDataModel
    /// The sentence was sent and its answer has not come back.
    public var isSending: Bool

    public init(text: TextFieldDataModel, send: ButtonDataModel, isSending: Bool) {
        self.text = text
        self.send = send
        self.isSending = isSending
    }
}

/// Where access to the calendar or Health stands, the button that asks for it, if any, and the ✕ that closes the card, if it can be.
public struct AccessCardDataModel: Equatable {
    public var title: String
    public var text: String
    public var textAccessibilityIdentifier: String? = nil
    public var allow: ButtonDataModel?
    public var close: ButtonDataModel? = nil

    public init(
        title: String,
        text: String,
        textAccessibilityIdentifier: String? = nil,
        allow: ButtonDataModel?,
        close: ButtonDataModel? = nil
    ) {
        self.title = title
        self.text = text
        self.textAccessibilityIdentifier = textAccessibilityIdentifier
        self.allow = allow
        self.close = close
    }
}

/// A large drawing that says what a screen is about.
public enum Illustration: Sendable, CaseIterable {
    case tony
}

/// A toolbar button that opens a menu; a checked item shows a checkmark.
public struct MenuDataModel: Equatable {
    public struct Item: Equatable {
        public var button: ButtonDataModel
        public var isChecked: Bool = false

        public init(button: ButtonDataModel, isChecked: Bool = false) {
            self.button = button
            self.isChecked = isChecked
        }
    }

    /// The VoiceOver label of the button.
    public var title: String
    public var systemImage: String
    public var items: [Item]
    public var accessibilityIdentifier: String? = nil

    public init(title: String, systemImage: String, items: [Item], accessibilityIdentifier: String? = nil) {
        self.title = title
        self.systemImage = systemImage
        self.items = items
        self.accessibilityIdentifier = accessibilityIdentifier
    }
}

/// A line that says what is on, with a button that undoes it.
public struct NoticeLineDataModel: Equatable {
    public var text: String
    public var undo: ButtonDataModel

    public init(text: String, undo: ButtonDataModel) {
        self.text = text
        self.undo = undo
    }
}

/// The floating + when it opens a menu of ways to add.
public struct FloatingMenuDataModel: Equatable {
    /// The VoiceOver label of the +.
    public var title: String
    public var systemImage: String
    public var items: [ButtonDataModel]
    public var accessibilityIdentifier: String? = nil

    public init(title: String, systemImage: String, items: [ButtonDataModel], accessibilityIdentifier: String? = nil) {
        self.title = title
        self.systemImage = systemImage
        self.items = items
        self.accessibilityIdentifier = accessibilityIdentifier
    }
}

/// A task to pick from a list: icon, name, cadence line and a chip, the whole row a button.
public struct TaskPickRowDataModel: Identifiable, Equatable {
    public var id: UUID
    public var icon: String
    public var title: String
    public var subtitle: String
    public var chip: ChipDataModel?
    /// Its title is the row's VoiceOver label.
    public var pick: ButtonDataModel

    public init(id: UUID, icon: String, title: String, subtitle: String, chip: ChipDataModel?, pick: ButtonDataModel) {
        self.id = id
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
        self.chip = chip
        self.pick = pick
    }
}

public struct TaskPickSectionDataModel: Identifiable, Equatable {
    public var id: String
    public var title: String
    public var rows: [TaskPickRowDataModel]

    public init(id: String, title: String, rows: [TaskPickRowDataModel]) {
        self.id = id
        self.title = title
        self.rows = rows
    }
}

/// The sheet that adds an existing task to today: a search field and the tasks, by section.
public struct AddToTodayDataModel: Equatable {
    public var title: String
    public var search: TextFieldDataModel
    public var sections: [TaskPickSectionDataModel]
    public var close: ButtonDataModel

    public init(
        title: String,
        search: TextFieldDataModel,
        sections: [TaskPickSectionDataModel],
        close: ButtonDataModel
    ) {
        self.title = title
        self.search = search
        self.sections = sections
        self.close = close
    }
}
