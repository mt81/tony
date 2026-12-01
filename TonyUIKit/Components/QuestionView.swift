import SwiftUI
import TonyUIModels

/// A question Tony asks, in the agenda or on the page: its text, then the button that answers it and Dismiss.
public struct QuestionView: View {
    private let model: QuestionDataModel

    public init(_ model: QuestionDataModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: TonySpacing.small) {
            Text(model.text)
                .tonyText(.body)
                .foregroundStyle(TonyColor.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: TonySpacing.medium) {
                CompactButton(model.answer, style: .primary)
                CompactButton(model.dismiss, style: .secondary)
            }
        }
        .padding(EdgeInsets(top: TonySpacing.tight, leading: TonySpacing.panelInset, bottom: TonySpacing.inset, trailing: TonySpacing.small))
    }
}

#if DEBUG
#Preview("Question") {
    QuestionView(
        QuestionDataModel(
            text: "Tony doesn't see your calendar yet, so he can't plan around your meetings.",
            answer: ButtonDataModel(title: "Connect calendar", action: Action(id: "preview") { _ in }),
            dismiss: ButtonDataModel(title: "Dismiss", action: Action(id: "preview") { _ in })
        )
    )
    .tonyPreview()
}
#endif
