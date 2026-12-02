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

/// The task as Tony read it, to review. The inline controls are not built yet.
struct TaskFormView: View {
    private let model: TaskFormDataModel

    init(_ model: TaskFormDataModel) {
        self.model = model
    }

    var body: some View {
        List {
            Section {
                IconField(model.icon)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }
            Section {
                TextFieldView(model.name, axis: .vertical)
                    .tonyText(.title)
                    .foregroundStyle(TonyColor.ink)
            }
            .glassRow()
            if let delete = model.delete {
                Section {
                    ButtonView(delete)
                }
                .glassRow()
            }
        }
        .scrollContentBackground(.hidden)
        .background(TonyColor.surface)
    }
}

/// Under a sub task, the wait before the next one: beside its label, or below it at the accessibility sizes.
private struct WaitLine: View {
    private let model: PickerDataModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(_ model: PickerDataModel) {
        self.model = model
    }

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: TonySpacing.xSmall))
            : AnyLayout(HStackLayout(spacing: TonySpacing.medium))
        layout {
            HStack(spacing: TonySpacing.xSmall) {
                Image(systemName: "hourglass")
                    .accessibilityHidden(true)
                Text(model.title)
            }
            .tonyText(.body)
            .foregroundStyle(TonyColor.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            DurationPicker(model)
                .menuIndicator(.hidden)
        }
        .padding(.bottom, TonySpacing.small)
    }
}

private struct DurationPicker: View {
    private let model: PickerDataModel

    init(_ model: PickerDataModel) {
        self.model = model
    }

    var body: some View {
        PickerView(model)
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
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
