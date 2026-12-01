import SwiftUI
import TonyUIModels

/// Where calendar access stands, with the button that asks for it.
public struct AccessCard: View {
    private let model: AccessCardDataModel

    public init(_ model: AccessCardDataModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: TonySpacing.small) {
            Text(model.title)
                .tonyText(.heading)
                .foregroundStyle(TonyColor.ink)
                .accessibilityAddTraits(.isHeader)
            Text(model.text)
                .tonyText(.body)
                .foregroundStyle(TonyColor.ink)
                .accessibilityIdentifier(ifPresent: model.textAccessibilityIdentifier)
            if let allow = model.allow {
                CompactButton(allow, style: .primary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(TonySpacing.panelInset)
        .raisedCard(cornerRadius: TonyRadius.tile)
    }
}

#if DEBUG
#Preview("Calendar card") {
    AccessCard(
        AccessCardDataModel(
            title: "Calendar",
            text: "Tony doesn't see your calendar yet, so he can't plan around your meetings.",
            allow: ButtonDataModel(title: "Plan around my events", action: Action(id: "preview") { _ in })
        )
    )
    .tonyPreview()
}

#Preview("Calendar card, largest text") {
    AccessCard(
        AccessCardDataModel(
            title: "Calendar",
            text: "Tony doesn't see your calendar yet, so he can't plan around your meetings.",
            allow: ButtonDataModel(title: "Plan around my events", action: Action(id: "preview") { _ in })
        )
    )
    .tonyPreview()
    .dynamicTypeSize(.accessibility5)
}
#endif
