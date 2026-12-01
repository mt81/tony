import SwiftUI
import TonyUIModels

/// Yesterday's tasks that were not checked off: each one to tick, then the button that plans today.
public struct YesterdayCard: View {
    private let model: YesterdayCardDataModel

    public init(_ model: YesterdayCardDataModel) {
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
            VStack(alignment: .leading, spacing: 0) {
                ForEach(model.items) { item in
                    TickRow(item)
                }
            }
            Button {
                model.plan.action.execute()
            } label: {
                Text(model.plan.title)
                    .tonyText(.labelLarge)
                    .foregroundStyle(TonyColor.onCta)
                    .padding(.horizontal, TonySpacing.page)
                    .padding(.vertical, TonySpacing.snug)
                    .frame(minHeight: TonySize.touchTarget)
                    .background(TonyColor.cta, in: .capsule)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(ifPresent: model.plan.accessibilityIdentifier)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(TonySpacing.panelInset)
        .raisedCard(cornerRadius: TonyRadius.tile)
    }
}

/// A task to tick: a ring, filled with a checkmark once ticked.
private struct TickRow: View {
    let model: ToggleDataModel

    init(_ model: ToggleDataModel) {
        self.model = model
    }

    var body: some View {
        Button {
            model.onChange.execute(!model.isOn)
        } label: {
            HStack(spacing: TonySpacing.medium) {
                CheckMarker(isChecked: model.isOn)
                Text(model.title)
                    .tonyText(.body)
                    .foregroundStyle(TonyColor.ink)
                    .multilineTextAlignment(.leading)
            }
            .frame(minHeight: TonySize.touchTarget)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(model.isOn ? .isSelected : [])
        .accessibilityIdentifier("yesterday-\(model.id)")
    }
}

/// A ring, or a filled circle with a checkmark: something to check off, or checked off.
struct CheckMarker: View {
    let isChecked: Bool
    var diameter = TonySize.marker

    var body: some View {
        ZStack {
            if isChecked {
                Circle()
                    .fill(TonyColor.accentText)
                Image(systemName: "checkmark")
                    .resizable()
                    .scaledToFit()
                    .fontWeight(.bold)
                    .frame(width: TonySize.checkmark, height: TonySize.checkmark)
                    .foregroundStyle(TonyColor.canvas)
            } else {
                Circle()
                    .strokeBorder(TonyColor.ring, lineWidth: TonySize.border)
            }
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("Yesterday card") {
    let items = [("Water the plants", false), ("Fold the laundry", true)].map { title, isOn in
        ToggleDataModel(id: title, title: title, isOn: isOn, onChange: Action(id: "preview") { _ in })
    }
    YesterdayCard(
        YesterdayCardDataModel(
            title: "Yesterday",
            text: "Tick what got done.",
            items: items,
            plan: ButtonDataModel(title: "Plan today", action: Action(id: "preview") { _ in })
        )
    )
    .tonyPreview()
}

#Preview("Yesterday card, largest text") {
    let items = [ToggleDataModel(id: "plants", title: "Water the plants", isOn: false, onChange: Action(id: "preview") { _ in })]
    YesterdayCard(
        YesterdayCardDataModel(
            title: "Yesterday",
            text: "Tick what got done.",
            items: items,
            plan: ButtonDataModel(title: "Plan today", action: Action(id: "preview") { _ in })
        )
    )
    .tonyPreview()
    .dynamicTypeSize(.accessibility5)
}
#endif
