import SwiftUI
import TonyUIModels

/// A small pill button: purple, or text only. Its title wraps at large text sizes.
public struct CompactButton: View {
    public enum Style {
        case primary
        case secondary
    }

    private let model: ButtonDataModel
    private let style: Style
    @ScaledMetric(relativeTo: .body) private var height = TonySize.compactButton

    public init(_ model: ButtonDataModel, style: Style) {
        self.model = model
        self.style = style
    }

    public var body: some View {
        Button {
            model.action.execute()
        } label: {
            Text(model.title)
                .tonyText(.labelLarge)
                .foregroundStyle(style == .primary ? TonyColor.onCta : TonyColor.ink)
                .multilineTextAlignment(.center)
                .padding(.horizontal, style == .primary ? TonySpacing.page : TonySpacing.xSmall)
                .padding(.vertical, TonySpacing.small)
                .frame(minHeight: height)
                .background(style == .primary ? TonyColor.accentText : .clear, in: .capsule)
                .frame(minHeight: TonySize.touchTarget)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(ifPresent: model.accessibilityIdentifier)
    }
}

#if DEBUG
#Preview("Compact buttons") {
    HStack(spacing: TonySpacing.medium) {
        CompactButton(ButtonDataModel(title: "Add", action: Action(id: "preview") { _ in }), style: .primary)
        CompactButton(ButtonDataModel(title: "Dismiss", action: Action(id: "preview") { _ in }), style: .secondary)
    }
    .tonyPreview()
}
#endif
