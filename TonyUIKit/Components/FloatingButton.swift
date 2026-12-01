import SwiftUI
import TonyUIModels

/// The action that creates something, on black glass, floating at the bottom of a tab: never in the tab bar.
public struct FloatingButton: View {
    private let model: ButtonDataModel
    @ScaledMetric(relativeTo: .title2) private var diameter = TonySize.floatingButton

    public init(_ model: ButtonDataModel) {
        self.model = model
    }

    public var body: some View {
        Button {
            model.action.execute()
        } label: {
            FloatingLabel(systemImage: model.systemImage ?? "plus", diameter: diameter)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.title)
        .accessibilityIdentifier(ifPresent: model.accessibilityIdentifier)
        // It doesn't grow past the largest standard size; a long press shows the large content viewer.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityShowsLargeContentViewer {
            Label(model.title, systemImage: model.systemImage ?? "plus")
        }
    }
}

/// The + when it opens a menu of ways to add, such as a new task or an existing one.
public struct FloatingMenu: View {
    private let model: FloatingMenuDataModel
    @ScaledMetric(relativeTo: .title2) private var diameter = TonySize.floatingButton

    public init(_ model: FloatingMenuDataModel) {
        self.model = model
    }

    public var body: some View {
        Menu {
            ForEach(model.items.indices, id: \.self) { index in
                ButtonView(model.items[index])
            }
        } label: {
            FloatingLabel(systemImage: model.systemImage, diameter: diameter)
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

private struct FloatingLabel: View {
    let systemImage: String
    let diameter: CGFloat

    var body: some View {
        Image(systemName: systemImage)
            .tonyText(.heading)
            .foregroundStyle(TonyColor.onCta)
            .frame(width: diameter, height: diameter)
            .glassEffect(.regular.tint(TonyColor.cta).interactive(), in: .circle)
    }
}

extension View {
    /// Floats the menu at the bottom trailing corner, above the tab bar, like the floating button.
    public func floatingMenu(_ model: FloatingMenuDataModel) -> some View {
        safeAreaInset(edge: .bottom, alignment: .trailing) {
            FloatingMenu(model)
                .padding([.trailing, .bottom], TonySpacing.page)
        }
    }

    /// Floats the button at the bottom trailing corner, above the tab bar. Scrolled content can scroll out from under it.
    public func floatingButton(_ model: ButtonDataModel) -> some View {
        safeAreaInset(edge: .bottom, alignment: .trailing) {
            FloatingButton(model)
                .padding([.trailing, .bottom], TonySpacing.page)
        }
    }
}

#if DEBUG
#Preview("Floating button") {
    TonyColor.surface
        .floatingButton(ButtonDataModel(title: "Add a task", systemImage: "plus", action: Action(id: "preview") { _ in }))
        .tonyPreview(padding: 0)
}

#Preview("Floating menu") {
    let items = ["New task", "Add an existing task"].map { ButtonDataModel(title: $0, action: Action(id: "preview") { _ in }) }
    TonyColor.surface
        .floatingMenu(FloatingMenuDataModel(title: "Add a task", systemImage: "plus", items: items))
        .tonyPreview(padding: 0)
}
#endif
