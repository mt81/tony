import SwiftUI
import TonyPresentation
import TonyUIKit
import TonyUIModels

/// The task sheet, drawn from its data model: the composer for a new task, then the form.
public struct TaskEditorScreen: View {
    private let model: TaskEditorDataModel

    public init(_ model: TaskEditorDataModel) {
        self.model = model
    }

    public var body: some View {
        NavigationStack {
            Group {
                if let composer = model.composer {
                    TaskComposerView(composer)
                } else if let form = model.form {
                    TaskFormView(form)
                }
            }
            .navigationTitle(model.title)
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    ButtonView(model.cancel)
                        .tint(TonyColor.ink)
                }
                ToolbarItem(placement: .confirmationAction) {
                    ButtonView(model.save)
                        .buttonStyle(.glassProminent)
                        .tint(TonyColor.cta)
                }
            }
        }
    }
}

/// The first step of a new task: Tony, and the box to describe the task in, above the keyboard.
struct TaskComposerView: View {
    private let model: TaskComposerDataModel

    init(_ model: TaskComposerDataModel) {
        self.model = model
    }

    var body: some View {
        ScrollView {
            VStack(spacing: TonySpacing.large) {
                TonyImage()
                    .frame(width: TonySize.tonyHeader, height: TonySize.tonyHeader)
                Text(model.prompt)
                    .tonyText(.bodySmall)
                    .foregroundStyle(TonyColor.muted)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, TonySpacing.small)
            .padding(.horizontal, TonySpacing.page)
        }
        .scrollDismissesKeyboard(.never)
        .safeAreaInset(edge: .bottom) {
            Composer(model.composer)
                .padding(.horizontal, TonySpacing.snug)
                .padding(.bottom, TonySpacing.snug)
                .background(TonyColor.surface)
        }
        .background(TonyColor.surface)
    }
}

#if DEBUG
#Preview("New task, typing") {
    TaskEditorScreen(PreviewSamples.taskComposer)
        .tonyPreview(padding: 0)
}

#Preview("New task, understood") {
    TaskEditorScreen(PreviewSamples.taskEditor)
        .tonyPreview(padding: 0)
}

#Preview("New task, largest text") {
    TaskEditorScreen(PreviewSamples.taskEditor)
        .tonyPreview(padding: 0)
        .dynamicTypeSize(.accessibility5)
}
#endif
