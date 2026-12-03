import SwiftUI
import TonyPresentation
import TonyUIKit
import TonyUIModels

/// The task as Tony read it, to review: every value changes in place, in the row that shows it.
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
            .listSectionSpacing(TonySpacing.inset)
            Section {
                TextFieldView(model.name, axis: .vertical)
                    .tonyText(.title)
                    .foregroundStyle(TonyColor.ink)
                    .lineLimit(1...4)
                    .frame(minHeight: TonySize.touchTarget)
            }
            .glassRow()
            Section {
                MenuRowView(model.type)
                repeatsRows
                goalRows
                if let deadline = model.deadline {
                    ToggleView(deadline.toggle)
                    if let date = deadline.date {
                        DatePickerView(date, layout: .calendar)
                    }
                }
            } header: {
                FormSectionHeader(model.scheduleHeader)
            }
            .glassRow()
            whenItFitsSection
            subtasksSection
            Section {
                moreRows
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

    @ViewBuilder
    private var repeatsRows: some View {
        if let repeats = model.repeats {
            MenuRowView(repeats.menu)
            if let custom = repeats.custom {
                MenuRowView(custom.frequency)
                if let count = custom.count {
                    StepperView(count)
                }
            }
        }
    }

    @ViewBuilder
    private var goalRows: some View {
        if let goal = model.goal {
            StepperView(goal.target)
            MenuRowView(goal.frequency)
        }
    }

    private var whenItFitsSection: some View {
        Section {
            MenuRowView(model.location)
            LabelToggleChips(model.days.chips, title: model.days.title)
            MultiMenuRowView(model.timeOfDay)
            ToggleView(model.weather.toggle)
            if !model.weather.conditions.isEmpty {
                IconToggleChips(model.weather.conditions)
            }
        } header: {
            FormSectionHeader(model.whenItFitsHeader)
        } footer: {
            if let footer = model.weather.footer {
                SectionFooter(footer)
            }
        }
        .glassRow()
    }

    private var subtasksSection: some View {
        let subtasks = model.subtasks
        return Section {
            ForEach(subtasks.subtasks) { subtask in
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: TonySpacing.medium) {
                        TextFieldView(subtask.name)
                            .tonyText(.bodyLarge)
                            .foregroundStyle(TonyColor.ink)
                        PickerMenuView(subtask.duration)
                    }
                    .frame(minHeight: TonySize.touchTarget)
                    if let wait = subtask.wait {
                        WaitLine(wait)
                    }
                }
            }
            .onMove { subtasks.move.execute(Move(source: $0, destination: $1)) }
            .onDelete { subtasks.delete.execute($0) }
            .deleteDisabled(!subtasks.canDelete)
            ButtonView(subtasks.add)
        } header: {
            FormSectionHeader(subtasks.header)
        }
        .glassRow()
    }

    private var moreRows: some View {
        DisclosureRowView(model.more.disclosure) {
            if let details = model.more.details {
                if let countedFrom = details.countedFrom {
                    MenuRowView(countedFrom.menu)
                    if let start = countedFrom.start {
                        DatePickerView(start)
                    }
                }
                MenuRowView(details.physical)
                MenuRowView(details.mental)
                MenuRowView(details.feeling)
                if let footer = details.footer {
                    SectionFooter(footer)
                }
            }
        }
    }
}

private struct SectionFooter: View {
    private let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .tonyText(.bodySmall)
            .foregroundStyle(TonyColor.muted)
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
            PickerMenuView(model)
        }
        .padding(.bottom, TonySpacing.small)
    }
}
