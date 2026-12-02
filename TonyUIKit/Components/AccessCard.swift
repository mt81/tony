import SwiftUI
import TonyUIModels

/// Where access to the calendar or Health stands, with the button that asks for it and, when the card can be closed, a ✕.
public struct AccessCard: View {
    private let model: AccessCardDataModel

    public init(_ model: AccessCardDataModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: TonySpacing.small) {
            HStack(alignment: .firstTextBaseline, spacing: TonySpacing.small) {
                Text(model.title)
                    .tonyText(.heading)
                    .foregroundStyle(TonyColor.ink)
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let close = model.close {
                    CloseButton(close)
                }
            }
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

/// A ✕ that closes the card it sits in, named for VoiceOver by its title.
private struct CloseButton: View {
    let model: ButtonDataModel

    init(_ model: ButtonDataModel) {
        self.model = model
    }

    var body: some View {
        Button {
            model.action.execute()
        } label: {
            Image(systemName: model.systemImage ?? "xmark")
                .tonyText(.label)
                .foregroundStyle(TonyColor.ink)
                .frame(width: TonySize.touchTarget, height: TonySize.touchTarget)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.title)
        .accessibilityIdentifier(ifPresent: model.accessibilityIdentifier)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityShowsLargeContentViewer {
            Label(model.title, systemImage: model.systemImage ?? "xmark")
        }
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

#Preview("Health card, with a close button") {
    AccessCard(
        AccessCardDataModel(
            title: "Your energy",
            text: "Tony can plan around how you slept and how your days go. He reads sleep, workouts, heart rate at night and steps.",
            allow: ButtonDataModel(title: "Plan with your sleep", action: Action(id: "preview") { _ in }),
            close: ButtonDataModel(title: "Close", systemImage: "xmark", action: Action(id: "preview") { _ in })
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
