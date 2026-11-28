import SwiftUI
import TonyUIModels

/// A question Tony asks inline: a title with a ✕, the question, and one answer button.
public struct QuestionCard: View {
    private let model: QuestionCardDataModel

    public init(_ model: QuestionCardDataModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: TonySpacing.small) {
            HStack(alignment: .center, spacing: TonySpacing.small) {
                Text(model.title)
                    .tonyText(.heading)
                    .foregroundStyle(TonyColor.ink)
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    model.close.action.execute()
                } label: {
                    Image(systemName: model.close.systemImage ?? "xmark")
                        .foregroundStyle(TonyColor.ink)
                        .frame(width: TonySize.touchTarget, height: TonySize.touchTarget)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.close.title)
                .accessibilityIdentifier(ifPresent: model.close.accessibilityIdentifier)
            }
            Text(model.text)
                .tonyText(.body)
                .foregroundStyle(TonyColor.ink)
            CtaButton(model.answer)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(TonySpacing.panelInset)
        .raisedCard(cornerRadius: TonyRadius.tile)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(ifPresent: model.accessibilityIdentifier)
    }
}

/// The dark capsule button of a card.
struct CtaButton: View {
    private let model: ButtonDataModel

    init(_ model: ButtonDataModel) {
        self.model = model
    }

    var body: some View {
        Button {
            model.action.execute()
        } label: {
            // Not a chip: a chip stays on one line, and this title must wrap at large text sizes.
            Text(model.title)
                .tonyText(.labelLarge)
                .foregroundStyle(TonyColor.onCta)
                .padding(.horizontal, TonySpacing.page)
                .padding(.vertical, TonySpacing.snug)
                .frame(minHeight: TonySize.touchTarget)
                .background(TonyColor.cta, in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(ifPresent: model.accessibilityIdentifier)
    }
}

#if DEBUG
@MainActor
private let previewQuestion = QuestionCardDataModel(
    title: "Already done?",
    text: "You added Groceries to today, at 4:30. Did you already do it?",
    answer: ButtonDataModel(title: "Done", action: Action(id: "preview") { _ in }),
    close: ButtonDataModel(title: "Close", systemImage: "xmark", action: Action(id: "preview") { _ in })
)

#Preview("Question card") {
    QuestionCard(previewQuestion)
        .tonyPreview()
}

#Preview("Question card, largest text") {
    QuestionCard(previewQuestion)
        .tonyPreview()
        .dynamicTypeSize(.accessibility5)
}
#endif
