import SwiftUI
import TonyUIModels

/// What every form row shows: its title, then its value, then what the row does. At the accessibility sizes the
/// value goes under the title, so neither is cut.
struct FormRowLabel<Accessory: View>: View {
    private let title: String
    private let value: String?
    private let accessory: Accessory
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(title: String, value: String? = nil, @ViewBuilder accessory: () -> Accessory) {
        self.title = title
        self.value = value
        self.accessory = accessory()
    }

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: TonySpacing.xSmall))
            : AnyLayout(HStackLayout(spacing: TonySpacing.small))
        layout {
            Text(title)
                .tonyText(.bodyLarge)
                .foregroundStyle(TonyColor.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: TonySpacing.small) {
                if let value {
                    Text(value)
                        .tonyText(.bodyLarge)
                        .foregroundStyle(TonyColor.muted)
                }
                accessory
            }
        }
        .multilineTextAlignment(.leading)
        .frame(minHeight: TonySize.touchTarget)
    }
}

extension FormRowLabel where Accessory == EmptyView {
    init(title: String, value: String? = nil) {
        self.init(title: title, value: value) { EmptyView() }
    }
}

private struct MenuIndicator: View {
    var body: some View {
        Image(systemName: "chevron.up.chevron.down")
            .tonyText(.labelSmall)
            .foregroundStyle(TonyColor.muted)
            .accessibilityHidden(true)
    }
}

/// The choices of a menu, the checked one marked; a separator follows the choice that means "nothing".
private struct MenuChoices: View {
    let model: PickerDataModel

    var body: some View {
        ForEach(model.options) { option in
            Button {
                model.onSelect.execute(option.id)
            } label: {
                if option.id == model.selectedID {
                    Label(option.title, systemImage: "checkmark")
                } else {
                    Text(option.title)
                }
            }
            if option.isNone {
                Divider()
            }
        }
    }
}

/// A form row that shows its value and opens a menu in place to pick another.
public struct MenuRowView: View {
    private let model: MenuRowDataModel

    public init(_ model: MenuRowDataModel) {
        self.model = model
    }

    public var body: some View {
        Menu {
            MenuChoices(model: model.choices)
        } label: {
            FormRowLabel(title: model.title, value: model.value) { MenuIndicator() }
                .contentShape(.rect)
        }
        .accessibilityIdentifier(ifPresent: model.accessibilityIdentifier)
    }
}

/// A form row whose menu ticks any number of values and stays open while the user ticks.
public struct MultiMenuRowView: View {
    private let model: MultiMenuRowDataModel

    public init(_ model: MultiMenuRowDataModel) {
        self.model = model
    }

    public var body: some View {
        Menu {
            MenuToggle(model.none)
            Divider()
            ForEach(model.items) { MenuToggle($0) }
        } label: {
            FormRowLabel(title: model.title, value: model.value) { MenuIndicator() }
                .contentShape(.rect)
        }
        .menuActionDismissBehavior(.disabled)
        .accessibilityIdentifier(ifPresent: model.accessibilityIdentifier)
    }
}

private struct MenuToggle: View {
    let model: ToggleDataModel

    init(_ model: ToggleDataModel) {
        self.model = model
    }

    var body: some View {
        Toggle(model.title, isOn: Binding(get: { model.isOn }, set: { model.onChange.execute($0) }))
    }
}

/// A menu that shows its choice, for a value inside a row of its own: the length of a step.
public struct PickerMenuView: View {
    private let model: PickerDataModel

    public init(_ model: PickerDataModel) {
        self.model = model
    }

    public var body: some View {
        Menu {
            MenuChoices(model: model)
        } label: {
            HStack(spacing: TonySpacing.xSmall) {
                Text(model.options.first { $0.id == model.selectedID }?.title ?? "")
                    .tonyText(.bodyLarge)
                    .foregroundStyle(TonyColor.muted)
                MenuIndicator()
            }
            .frame(minHeight: TonySize.touchTarget)
            .contentShape(.rect)
        }
        .fixedSize()
    }
}

/// A form row that shows or hides what belongs to it, in place.
public struct DisclosureRowView<Content: View>: View {
    private let model: DisclosureDataModel
    private let content: Content

    public init(_ model: DisclosureDataModel, @ViewBuilder content: () -> Content) {
        self.model = model
        self.content = content()
    }

    public var body: some View {
        DisclosureGroup(isExpanded: Binding(get: { model.isExpanded }, set: { model.toggle.execute($0) })) {
            content
        } label: {
            FormRowLabel(title: model.title, value: model.isExpanded ? nil : model.value)
                .accessibilityIdentifier(ifPresent: model.accessibilityIdentifier)
        }
    }
}

/// A row titled at its leading end with round chips at its trailing end, such as the weekdays by their initials.
/// The chips share the width of the row, up to the touch target; at the accessibility sizes the title goes above them.
public struct LabelToggleChips: View {
    private let title: String
    private let items: [LabelToggleDataModel]
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(_ items: [LabelToggleDataModel], title: String) {
        self.title = title
        self.items = items
    }

    public var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: TonySpacing.small))
            : AnyLayout(HStackLayout(spacing: TonySpacing.small))
        layout {
            Text(title)
                .tonyText(.bodyLarge)
                .foregroundStyle(TonyColor.ink)
            chips
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private var chips: some View {
        HStack(spacing: TonySpacing.hairline) {
            ForEach(items) { item in
                Button {
                    item.onChange.execute(!item.isOn)
                } label: {
                    Circle()
                        .fill(item.isOn ? TonyColor.accent : TonyColor.glass)
                        .overlay {
                            Text(item.label)
                                .tonyText(.label)
                                .foregroundStyle(item.isOn ? TonyColor.onAccent : TonyColor.ink)
                                .fixedSize()
                        }
                        .frame(maxWidth: TonySize.touchTarget)
                        .frame(height: TonySize.touchTarget)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(item.isOn ? .isSelected : [])
            }
        }
    }
}

/// Toggles drawn as chips with a symbol and a name, any number of them on.
public struct IconToggleChips: View {
    private let items: [IconToggleDataModel]

    public init(_ items: [IconToggleDataModel]) {
        self.items = items
    }

    public var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: TonySize.chipMinimum), spacing: TonySpacing.small)], spacing: TonySpacing.small) {
            ForEach(items) { item in
                Button {
                    item.onChange.execute(!item.isOn)
                } label: {
                    VStack(spacing: TonySpacing.xSmall) {
                        Image(systemName: item.systemImage)
                            .symbolVariant(item.isOn ? .fill : .none)
                            .tonyText(.bodyLarge)
                        Text(item.title)
                            .tonyText(.caption)
                    }
                    .foregroundStyle(item.isOn ? TonyColor.onAccent : TonyColor.ink)
                    .frame(maxWidth: .infinity, minHeight: TonySize.touchTarget)
                    .padding(.vertical, TonySpacing.tight)
                    .background(item.isOn ? TonyColor.accent : TonyColor.glass, in: .rect(cornerRadius: TonyRadius.card))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(item.isOn ? .isSelected : [])
                .accessibilityIdentifier(ifPresent: item.accessibilityIdentifier)
            }
        }
    }
}

#if DEBUG
#Preview("Form rows") {
    let none = Action<NoParameters, String>(id: "preview") { _ in }
    let toggle = Action<NoParameters, Bool>(id: "preview") { _ in }
    List {
        Section {
            MenuRowView(
                MenuRowDataModel(
                    PickerDataModel(
                        title: "Repeats",
                        options: [.init(id: "never", title: "Never", isNone: true), .init(id: "day", title: "Every day"), .init(id: "week", title: "Every week")],
                        selectedID: "week",
                        onSelect: none
                    )
                )
            )
            MultiMenuRowView(
                MultiMenuRowDataModel(
                    title: "Time of day",
                    value: "Morning and evening",
                    none: ToggleDataModel(id: "any", title: "Any time", isOn: false, onChange: toggle),
                    items: [
                        ToggleDataModel(id: "morning", title: "Morning", isOn: true, onChange: toggle),
                        ToggleDataModel(id: "evening", title: "Evening", isOn: true, onChange: toggle),
                    ]
                )
            )
            ToggleView(ToggleDataModel(id: "deadline", title: "Deadline", value: "Nov 20", isOn: true, onChange: toggle))
            StepperView(StepperDataModel(title: "Target", valueText: "3 a week", value: 3, range: 1...7, onChange: Action(id: "preview") { _ in }))
            LabelToggleChips(["M", "T", "W", "T", "F", "S", "S"].enumerated().map { index, label in
                LabelToggleDataModel(id: String(index), label: label, title: label, isOn: index == 1, onChange: toggle)
            }, title: "Days")
        }
        .glassRow()
    }
    .scrollContentBackground(.hidden)
    .background(TonyColor.surface)
    .tonyPreview(padding: 0)
}

#Preview("Icon toggle chips") {
    let weather = [("sun.max", "Clear", true), ("sun.haze", "Fair", true), ("cloud.sun", "Partly cloudy", false), ("cloud", "Cloudy", false), ("cloud.fog", "Fog", false), ("cloud.rain", "Rain", false), ("cloud.sleet", "Sleet", false), ("cloud.snow", "Snow", false), ("cloud.bolt", "Thunder", false)]
    IconToggleChips(weather.map { systemImage, title, isOn in
        IconToggleDataModel(id: title, systemImage: systemImage, title: title, isOn: isOn, onChange: Action(id: "preview") { _ in })
    })
    .tonyPreview()
}
#endif
