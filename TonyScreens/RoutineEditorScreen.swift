import SwiftUI
import TonyPresentation
import TonyUIKit
import TonyUIModels

/// The form for the name and the usual week, drawn from its data model.
public struct RoutineEditorScreen: View {
    private let model: RoutineEditorDataModel

    public init(_ model: RoutineEditorDataModel) {
        self.model = model
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextFieldView(model.name)
                }
                Section {
                    TextFieldView(model.description)
                        .submitLabel(.done)
                } footer: {
                    if let footer = model.descriptionFooter {
                        Text(footer)
                    }
                }
                Section(model.daysHeader) {
                    ForEach(model.days) { day in
                        PickerView(day.picker)
                    }
                }
                Section {
                    TimePickerView(model.workStart)
                    TimePickerView(model.workEnd)
                } header: {
                    Text(model.workHeader)
                } footer: {
                    if let footer = model.workFooter {
                        Text(footer)
                    }
                }
                Section {
                    TimePickerView(model.lunchStart)
                    TimePickerView(model.lunchEnd)
                } header: {
                    Text(model.lunchHeader)
                } footer: {
                    if let footer = model.lunchFooter {
                        Text(footer)
                    }
                }
                Section(model.sleepHeader) {
                    TimePickerView(model.wakeTime)
                    TimePickerView(model.bedtime)
                }
            }
            .scrollContentBackground(.hidden)
            .background(TonyColor.surface)
            .navigationTitle(model.title)
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    ButtonView(model.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    ButtonView(model.save)
                }
            }
        }
    }
}

#if DEBUG
#Preview("Routine form") {
    RoutineEditorScreen(PreviewSamples.routineEditor())
        .tonyPreview(padding: 0)
}

#Preview("Routine form, description not read, work hours wrong") {
    RoutineEditorScreen(
        PreviewSamples.routineEditor(
            workFooter: "Work has to end after it starts.",
            descriptionFooter: "Tony could not read that. Fill in the form below."
        )
    )
    .tonyPreview(padding: 0)
}
#endif
