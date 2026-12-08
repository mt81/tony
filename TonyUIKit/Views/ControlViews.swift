import SwiftUI
import TonyUIModels

// System controls drawn from their data models. A change the user makes is reported through the data model;
// the control shows it once a new data model comes back.

public struct ButtonView: View {
    private let model: ButtonDataModel

    public init(_ model: ButtonDataModel) {
        self.model = model
    }

    public var body: some View {
        Group {
            if let systemImage = model.systemImage {
                Button(model.title, systemImage: systemImage, role: model.role.buttonRole) { model.action.execute() }
            } else {
                Button(model.title, role: model.role.buttonRole) { model.action.execute() }
            }
        }
        .disabled(!model.isEnabled)
        .accessibilityIdentifier(ifPresent: model.accessibilityIdentifier)
    }
}

public struct TextFieldView: View {
    private let model: TextFieldDataModel
    private let axis: Axis

    /// A vertical axis lets long text wrap onto more lines.
    public init(_ model: TextFieldDataModel, axis: Axis = .horizontal) {
        self.model = model
        self.axis = axis
    }

    public var body: some View {
        TextField(model.title, text: Binding(get: { model.text }, set: { model.onChange.execute($0) }), prompt: Text(model.prompt ?? model.title), axis: axis)
            .onSubmit { model.onSubmit?.execute() }
            .accessibilityIdentifier(ifPresent: model.accessibilityIdentifier)
    }
}

public struct ToggleView: View {
    private let model: ToggleDataModel

    public init(_ model: ToggleDataModel) {
        self.model = model
    }

    public var body: some View {
        Toggle(isOn: Binding(get: { model.isOn }, set: { model.onChange.execute($0) })) {
            FormRowLabel(title: model.title, value: model.value)
        }
        .accessibilityIdentifier(ifPresent: model.accessibilityIdentifier)
    }
}

public struct StepperView: View {
    private let model: StepperDataModel

    public init(_ model: StepperDataModel) {
        self.model = model
    }

    public var body: some View {
        Stepper(value: Binding(get: { model.value }, set: { model.onChange.execute($0) }), in: model.range, step: model.step) {
            FormRowLabel(title: model.title, value: model.valueText)
        }
    }
}

public struct PickerView: View {
    private let model: PickerDataModel

    public init(_ model: PickerDataModel) {
        self.model = model
    }

    public var body: some View {
        Picker(model.title, selection: Binding(get: { model.selectedID }, set: { model.onSelect.execute($0) })) {
            ForEach(model.options) { option in
                Text(option.title).tag(option.id)
            }
        }
    }
}

/// The choices side by side, one picked.
public struct SegmentedPickerView: View {
    private let model: PickerDataModel

    public init(_ model: PickerDataModel) {
        self.model = model
    }

    public var body: some View {
        PickerView(model)
            .pickerStyle(.segmented)
    }
}

public struct DatePickerView: View {
    private let model: DatePickerDataModel

    public init(_ model: DatePickerDataModel) {
        self.model = model
    }

    public var body: some View {
        DatePicker(
            model.title,
            selection: Binding(get: { model.date }, set: { model.onChange.execute($0) }),
            displayedComponents: model.includesTime ? [.date, .hourAndMinute] : .date
        )
    }
}

public struct TimePickerView: View {
    private let model: TimePickerDataModel

    public init(_ model: TimePickerDataModel) {
        self.model = model
    }

    public var body: some View {
        DatePicker(model.title, selection: Binding(get: { model.time }, set: { model.onChange.execute($0) }), displayedComponents: .hourAndMinute)
    }
}

extension View {
    /// Shows the alert while the data model is there.
    public func alert(_ model: AlertDataModel?) -> some View {
        // Each button's action closes the alert by clearing its data model, so closing it here would run the dismiss after another button.
        alert(model?.title ?? "", isPresented: Binding(get: { model != nil }, set: { _ in })) {
            if let model {
                ForEach(Array(model.actions.enumerated()), id: \.offset) { _, action in
                    Button(action.title, role: action.role.buttonRole) { action.action.execute() }
                        .accessibilityIdentifier(ifPresent: action.accessibilityIdentifier)
                }
                Button(model.dismiss.title, role: .cancel) { model.dismiss.action.execute() }
                    .accessibilityIdentifier(ifPresent: model.dismiss.accessibilityIdentifier)
            }
        } message: {
            if let message = model?.message {
                Text(message)
            }
        }
    }
}

extension ButtonDataModel.Role {
    var buttonRole: ButtonRole? {
        switch self {
        case .normal: nil
        case .cancel: .cancel
        case .destructive: .destructive
        }
    }
}

extension View {
    /// A list row that shows only its content: no separator, no system background, side margins, a gap below.
    public func plainRow(gapBelow: CGFloat = TonySpacing.small, margin: CGFloat = TonySpacing.page) -> some View {
        listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: margin, bottom: gapBelow, trailing: margin))
    }

    /// Sets the label only when there is one, so views without one keep the label of their content.
    @ViewBuilder
    public func accessibilityLabel(ifPresent label: String?) -> some View {
        if let label {
            accessibilityLabel(label)
        } else {
            self
        }
    }

    /// Sets the identifier only when there is one, so views without one keep the system's.
    @ViewBuilder
    public func accessibilityIdentifier(ifPresent identifier: String?) -> some View {
        if let identifier {
            accessibilityIdentifier(identifier)
        } else {
            self
        }
    }
}

#if DEBUG
#Preview("Controls") {
    Form {
        Section {
            TextFieldView(TextFieldDataModel(title: "Name", text: "", onChange: Action(id: "preview") { _ in }))
            TextFieldView(TextFieldDataModel(title: "Name", text: "Water the plants", onChange: Action(id: "preview") { _ in }))
            PickerView(
                PickerDataModel(
                    title: "Occurrence",
                    options: [.init(id: "once", title: "Once"), .init(id: "recurring", title: "Recurring")],
                    selectedID: "recurring",
                    onSelect: Action(id: "preview") { _ in }
                )
            )
            SegmentedPickerView(
                PickerDataModel(
                    title: "Deadline",
                    options: [.init(id: "none", title: "None"), .init(id: "exactlyAt", title: "Exactly at"), .init(id: "anytimeBefore", title: "Anytime before")],
                    selectedID: "none",
                    onSelect: Action(id: "preview") { _ in }
                )
            )
            DatePickerView(DatePickerDataModel(title: "Date", date: .now, onChange: Action(id: "preview") { _ in }))
            DatePickerView(DatePickerDataModel(title: "Date and time", date: .now, includesTime: true, onChange: Action(id: "preview") { _ in }))
            TimePickerView(TimePickerDataModel(title: "Starts", time: .now, onChange: Action(id: "preview") { _ in }))
        }
        Section {
            ButtonView(ButtonDataModel(title: "Add a step", action: Action(id: "preview") { _ in }))
            ButtonView(ButtonDataModel(title: "Save", systemImage: "checkmark", isEnabled: false, action: Action(id: "preview") { _ in }))
            ButtonView(ButtonDataModel(title: "Delete task", role: .destructive, action: Action(id: "preview") { _ in }))
        }
    }
    .scrollContentBackground(.hidden)
    .tonyPreview(padding: 0)
}

#Preview("Alert") {
    TonyColor.surface
        .alert(AlertDataModel(title: "Your tasks could not be saved", dismiss: ButtonDataModel(title: "OK", role: .cancel, action: Action(id: "preview") { _ in })))
        .tonyPreview(padding: 0)
}

#Preview("Alert with a question") {
    TonyColor.surface
        .alert(
            AlertDataModel(
                title: "Already done?",
                message: "You added Groceries to today, at 4:30. Did you already do it?",
                actions: [ButtonDataModel(title: "Done", action: Action(id: "preview") { _ in })],
                dismiss: ButtonDataModel(title: "Not yet", role: .cancel, action: Action(id: "preview") { _ in })
            )
        )
        .tonyPreview(padding: 0)
}
#endif
