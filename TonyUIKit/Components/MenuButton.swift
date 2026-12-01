import SwiftUI
import TonyUIModels

/// A round white button that opens a menu; the item that is on shows a checkmark.
public struct MenuButton: View {
    private let model: MenuDataModel

    public init(_ model: MenuDataModel) {
        self.model = model
    }

    public var body: some View {
        Menu {
            ForEach(model.items.indices, id: \.self) { index in
                let item = model.items[index]
                Toggle(isOn: Binding(get: { item.isChecked }, set: { _ in item.button.action.execute() })) {
                    Label(item.button.title, systemImage: item.button.systemImage ?? "")
                }
                .disabled(!item.button.isEnabled)
                .accessibilityIdentifier(ifPresent: item.button.accessibilityIdentifier)
            }
        } label: {
            Image(systemName: model.systemImage)
                .tonyText(.label)
                .foregroundStyle(TonyColor.ink)
                .frame(width: TonySize.touchTarget, height: TonySize.touchTarget)
                .raisedCard(cornerRadius: TonySize.touchTarget / 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.title)
        .accessibilityIdentifier(ifPresent: model.accessibilityIdentifier)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityShowsLargeContentViewer {
            Label(model.title, systemImage: model.systemImage)
        }
    }
}

/// A line that says what is on, followed by a button that undoes it.
public struct NoticeLine: View {
    private let model: NoticeLineDataModel

    public init(_ model: NoticeLineDataModel) {
        self.model = model
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: TonySpacing.small) {
            Text(model.text)
                .tonyText(.bodySmall)
                .foregroundStyle(TonyColor.ink)
            Button(model.undo.title) {
                model.undo.action.execute()
            }
            .tonyText(.label)
            .foregroundStyle(TonyColor.accentText)
            .buttonStyle(.plain)
            .frame(minHeight: TonySize.touchTarget)
            .contentShape(.rect)
            .accessibilityIdentifier(ifPresent: model.undo.accessibilityIdentifier)
        }
        .padding(.horizontal, TonySpacing.page)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#if DEBUG
#Preview("Menu button") {
    let action = Action(id: "preview") { (_: Void) in }
    MenuButton(
        MenuDataModel(
            title: "Day options",
            systemImage: "ellipsis",
            items: [
                .init(button: ButtonDataModel(title: "Skip today", systemImage: "pause", action: action)),
                .init(button: ButtonDataModel(title: "Keep today lighter", systemImage: "circle.lefthalf.filled", action: action), isChecked: true),
            ]
        )
    )
    .tonyPreview()
}

#Preview("Notice line") {
    NoticeLine(NoticeLineDataModel(text: "Keep today lighter is on.", undo: ButtonDataModel(title: "Undo", action: Action(id: "preview") { _ in })))
        .tonyPreview()
}
#endif
