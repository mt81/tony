import Foundation

// What a view needs to draw itself, and the functions it calls when the user acts on it.
// The values are already final: text is localised and formatted, and nothing is left for the view to decide.

public struct ButtonDataModel {
    public enum Role: Sendable {
        case normal
        case cancel
        case destructive
    }

    public var title: String
    public var systemImage: String? = nil
    public var role: Role = .normal
    public var isEnabled: Bool = true
    public var accessibilityIdentifier: String? = nil
    public var action: any Executable<Void>

    public init(
        title: String,
        systemImage: String? = nil,
        role: Role = .normal,
        isEnabled: Bool = true,
        accessibilityIdentifier: String? = nil,
        action: any Executable<Void>
    ) {
        self.title = title
        self.systemImage = systemImage
        self.role = role
        self.isEnabled = isEnabled
        self.accessibilityIdentifier = accessibilityIdentifier
        self.action = action
    }
}

extension ButtonDataModel: Equatable {
    public static func == (lhs: ButtonDataModel, rhs: ButtonDataModel) -> Bool {
        lhs.title == rhs.title
            && lhs.systemImage == rhs.systemImage
            && lhs.role == rhs.role
            && lhs.isEnabled == rhs.isEnabled
            && lhs.accessibilityIdentifier == rhs.accessibilityIdentifier
            && lhs.action.isEqual(to: rhs.action)
    }
}

public struct TextFieldDataModel {
    public var title: String
    public var text: String
    /// Shown while the field is empty; the title when nil.
    public var prompt: String? = nil
    public var accessibilityIdentifier: String? = nil
    public var onChange: any Executable<String>
    /// Run when the user presses return; nil when return does nothing special.
    public var onSubmit: (any Executable<Void>)? = nil

    public init(
        title: String,
        text: String,
        prompt: String? = nil,
        accessibilityIdentifier: String? = nil,
        onChange: any Executable<String>,
        onSubmit: (any Executable<Void>)? = nil
    ) {
        self.title = title
        self.text = text
        self.prompt = prompt
        self.accessibilityIdentifier = accessibilityIdentifier
        self.onChange = onChange
        self.onSubmit = onSubmit
    }
}

extension TextFieldDataModel: Equatable {
    public static func == (lhs: TextFieldDataModel, rhs: TextFieldDataModel) -> Bool {
        lhs.title == rhs.title
            && lhs.text == rhs.text
            && lhs.prompt == rhs.prompt
            && lhs.accessibilityIdentifier == rhs.accessibilityIdentifier
            && lhs.onChange.isEqual(to: rhs.onChange)
            && isEqual(lhs.onSubmit, rhs.onSubmit)
    }
}

public struct ToggleDataModel: Identifiable {
    public var id: String
    public var title: String
    /// Beside the title when the toggle is a row of its own: the date a deadline falls on.
    public var value: String? = nil
    public var isOn: Bool
    public var accessibilityIdentifier: String? = nil
    public var onChange: any Executable<Bool>

    public init(
        id: String,
        title: String,
        value: String? = nil,
        isOn: Bool,
        accessibilityIdentifier: String? = nil,
        onChange: any Executable<Bool>
    ) {
        self.id = id
        self.title = title
        self.value = value
        self.isOn = isOn
        self.accessibilityIdentifier = accessibilityIdentifier
        self.onChange = onChange
    }
}

extension ToggleDataModel: Equatable {
    public static func == (lhs: ToggleDataModel, rhs: ToggleDataModel) -> Bool {
        lhs.id == rhs.id && lhs.title == rhs.title && lhs.value == rhs.value && lhs.isOn == rhs.isOn
            && lhs.accessibilityIdentifier == rhs.accessibilityIdentifier && lhs.onChange.isEqual(to: rhs.onChange)
    }
}

/// A toggle drawn as a round chip with a short label, such as a weekday's initial; the title is what VoiceOver reads.
public struct LabelToggleDataModel: Identifiable {
    public var id: String
    public var label: String
    public var title: String
    public var isOn: Bool
    public var onChange: any Executable<Bool>

    public init(id: String, label: String, title: String, isOn: Bool, onChange: any Executable<Bool>) {
        self.id = id
        self.label = label
        self.title = title
        self.isOn = isOn
        self.onChange = onChange
    }
}

extension LabelToggleDataModel: Equatable {
    public static func == (lhs: LabelToggleDataModel, rhs: LabelToggleDataModel) -> Bool {
        lhs.id == rhs.id && lhs.label == rhs.label && lhs.title == rhs.title && lhs.isOn == rhs.isOn && lhs.onChange.isEqual(to: rhs.onChange)
    }
}

/// A toggle drawn as a symbol; the title is what VoiceOver reads.
public struct IconToggleDataModel: Identifiable {
    public var id: String
    /// An SF Symbol, without its fill variant: the view fills it when on.
    public var systemImage: String
    public var title: String
    public var isOn: Bool
    public var accessibilityIdentifier: String? = nil
    public var onChange: any Executable<Bool>

    public init(
        id: String,
        systemImage: String,
        title: String,
        isOn: Bool,
        accessibilityIdentifier: String? = nil,
        onChange: any Executable<Bool>
    ) {
        self.id = id
        self.systemImage = systemImage
        self.title = title
        self.isOn = isOn
        self.accessibilityIdentifier = accessibilityIdentifier
        self.onChange = onChange
    }
}

extension IconToggleDataModel: Equatable {
    public static func == (lhs: IconToggleDataModel, rhs: IconToggleDataModel) -> Bool {
        lhs.id == rhs.id && lhs.systemImage == rhs.systemImage && lhs.title == rhs.title && lhs.isOn == rhs.isOn
            && lhs.accessibilityIdentifier == rhs.accessibilityIdentifier && lhs.onChange.isEqual(to: rhs.onChange)
    }
}

public struct StepperDataModel {
    public var title: String
    /// Beside the title, when the title does not say the value: "3 a week".
    public var valueText: String? = nil
    public var value: Int
    public var range: ClosedRange<Int>
    public var step: Int = 1
    public var onChange: any Executable<Int>

    public init(
        title: String,
        valueText: String? = nil,
        value: Int,
        range: ClosedRange<Int>,
        step: Int = 1,
        onChange: any Executable<Int>
    ) {
        self.title = title
        self.valueText = valueText
        self.value = value
        self.range = range
        self.step = step
        self.onChange = onChange
    }
}

extension StepperDataModel: Equatable {
    public static func == (lhs: StepperDataModel, rhs: StepperDataModel) -> Bool {
        lhs.title == rhs.title
            && lhs.value == rhs.value
            && lhs.valueText == rhs.valueText
            && lhs.range == rhs.range
            && lhs.step == rhs.step
            && lhs.onChange.isEqual(to: rhs.onChange)
    }
}

public struct PickerDataModel {
    public struct Option: Identifiable, Hashable, Sendable {
        public var id: String
        public var title: String
        /// The choice that means "nothing": a menu draws a separator after it.
        public var isNone: Bool = false

        public init(id: String, title: String, isNone: Bool = false) {
            self.id = id
            self.title = title
            self.isNone = isNone
        }
    }

    public var title: String
    public var options: [Option]
    public var selectedID: String
    public var onSelect: any Executable<String>

    public init(title: String, options: [Option], selectedID: String, onSelect: any Executable<String>) {
        self.title = title
        self.options = options
        self.selectedID = selectedID
        self.onSelect = onSelect
    }
}

extension PickerDataModel: Equatable {
    public static func == (lhs: PickerDataModel, rhs: PickerDataModel) -> Bool {
        lhs.title == rhs.title && lhs.options == rhs.options && lhs.selectedID == rhs.selectedID && lhs.onSelect.isEqual(to: rhs.onSelect)
    }
}

/// A form row that shows its value and opens a menu to pick another, in place.
public struct MenuRowDataModel: Equatable {
    public var title: String
    public var value: String
    public var accessibilityIdentifier: String? = nil
    public var choices: PickerDataModel
}

extension MenuRowDataModel {
    /// The row of a menu that picks one choice; it shows that choice unless told to show something else.
    public init(_ choices: PickerDataModel, value: String? = nil, accessibilityIdentifier: String? = nil) {
        self.init(
            title: choices.title,
            value: value ?? choices.options.first { $0.id == choices.selectedID }?.title ?? "",
            accessibilityIdentifier: accessibilityIdentifier,
            choices: choices
        )
    }
}

/// A form row whose menu ticks any number of values and stays open while the user ticks. Ticking none is its own item.
public struct MultiMenuRowDataModel: Equatable {
    public var title: String
    public var value: String
    public var accessibilityIdentifier: String? = nil
    /// The item that means "nothing": ticked while no other is, and a separator follows it.
    public var none: ToggleDataModel
    public var items: [ToggleDataModel]

    public init(
        title: String,
        value: String,
        accessibilityIdentifier: String? = nil,
        none: ToggleDataModel,
        items: [ToggleDataModel]
    ) {
        self.title = title
        self.value = value
        self.accessibilityIdentifier = accessibilityIdentifier
        self.none = none
        self.items = items
    }
}

/// A form row that shows or hides what belongs to it, in place.
public struct DisclosureDataModel {
    public var title: String
    /// What is inside, said in a few words, while it is collapsed.
    public var value: String
    public var isExpanded: Bool
    public var accessibilityIdentifier: String? = nil
    public var toggle: any Executable<Bool>

    public init(
        title: String,
        value: String,
        isExpanded: Bool,
        accessibilityIdentifier: String? = nil,
        toggle: any Executable<Bool>
    ) {
        self.title = title
        self.value = value
        self.isExpanded = isExpanded
        self.accessibilityIdentifier = accessibilityIdentifier
        self.toggle = toggle
    }
}

extension DisclosureDataModel: Equatable {
    public static func == (lhs: DisclosureDataModel, rhs: DisclosureDataModel) -> Bool {
        lhs.title == rhs.title && lhs.value == rhs.value && lhs.isExpanded == rhs.isExpanded
            && lhs.accessibilityIdentifier == rhs.accessibilityIdentifier && lhs.toggle.isEqual(to: rhs.toggle)
    }
}

/// Picks a day, and a time when asked to.
public struct DatePickerDataModel {
    public var title: String
    public var date: Date
    /// Picks the time too.
    public var includesTime: Bool = false
    public var onChange: any Executable<Date>

    public init(title: String, date: Date, includesTime: Bool = false, onChange: any Executable<Date>) {
        self.title = title
        self.date = date
        self.includesTime = includesTime
        self.onChange = onChange
    }
}

extension DatePickerDataModel: Equatable {
    public static func == (lhs: DatePickerDataModel, rhs: DatePickerDataModel) -> Bool {
        lhs.title == rhs.title && lhs.date == rhs.date && lhs.includesTime == rhs.includesTime && lhs.onChange.isEqual(to: rhs.onChange)
    }
}

/// Picks a time of day. Only the hour and minute of the date count.
public struct TimePickerDataModel {
    public var title: String
    public var time: Date
    public var onChange: any Executable<Date>

    public init(title: String, time: Date, onChange: any Executable<Date>) {
        self.title = title
        self.time = time
        self.onChange = onChange
    }
}

extension TimePickerDataModel: Equatable {
    public static func == (lhs: TimePickerDataModel, rhs: TimePickerDataModel) -> Bool {
        lhs.title == rhs.title && lhs.time == rhs.time && lhs.onChange.isEqual(to: rhs.onChange)
    }
}

public struct AlertDataModel: Equatable {
    public var title: String
    public var message: String? = nil
    /// Buttons shown before the dismiss button.
    public var actions: [ButtonDataModel] = []
    public var dismiss: ButtonDataModel

    public init(title: String, message: String? = nil, actions: [ButtonDataModel] = [], dismiss: ButtonDataModel) {
        self.title = title
        self.message = message
        self.actions = actions
        self.dismiss = dismiss
    }
}

/// Two optional executables are equal when both are missing, or both are there and equal.
private func isEqual(_ lhs: (any Executable)?, _ rhs: (any Executable)?) -> Bool {
    switch (lhs, rhs) {
    case (nil, nil): true
    case let (lhs?, rhs?): lhs.isEqual(to: rhs)
    default: false
    }
}

/// Rows of a list the user dragged: where they were, and where they go.
public struct Move: Equatable, Sendable {
    public var source: IndexSet
    public var destination: Int

    public init(source: IndexSet, destination: Int) {
        self.source = source
        self.destination = destination
    }
}
