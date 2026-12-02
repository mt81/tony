import Foundation
import TonyCore
import TonyUIModels

extension TaskEditor {
    /// The sheet for this state. The feature that shows it decides what cancelling, saving and deleting do.
    @MainActor
    static func dataModel(
        for state: State,
        context: PresentationContext,
        edit: @escaping @MainActor (Action) -> Void,
        cancel: any Executable<Void>,
        save: any Executable<Void>,
        delete: any Executable<Void>
    ) -> TaskEditorDataModel {
        let locale = context.locale

        return TaskEditorDataModel(
            id: state.task.id,
            title: state.isNew ? localized("New task", locale) : localized("Edit task", locale),
            composer: state.stage == .reviewing ? nil : composer(state, locale: locale, edit: edit),
            form: state.stage == .reviewing ? form(state, context: context, edit: edit, delete: delete) : nil,
            cancel: ButtonDataModel(title: localized("Cancel", locale), systemImage: "xmark", role: .cancel, action: cancel),
            save: ButtonDataModel(
                title: localized("Save", locale),
                systemImage: "checkmark",
                isEnabled: state.isValid,
                accessibilityIdentifier: "saveTask",
                action: save
            )
        )
    }

    private static func composer(_ state: State, locale: Locale, edit: @escaping @MainActor (Action) -> Void) -> TaskComposerDataModel {
        let isReading = state.stage == .reading
        return TaskComposerDataModel(
            prompt: localized("Describe your task", locale),
            composer: ComposerDataModel(
                text: TextFieldDataModel(
                    title: localized("Describe your task", locale),
                    text: state.sentence,
                    prompt: localized("Water the plants every 5 days", locale),
                    accessibilityIdentifier: "taskSentence",
                    onChange: TonyUIModels.Action(id: "sentenceChanged") { edit(.sentenceChanged($0)) },
                    onSubmit: TonyUIModels.Action(id: "sentenceSent") { _ in edit(.sentenceSent) }
                ),
                send: ButtonDataModel(
                    title: localized("Send", locale),
                    systemImage: "arrow.up",
                    isEnabled: !isReading && !state.trimmedSentence.isEmpty,
                    accessibilityIdentifier: "sendTask",
                    action: TonyUIModels.Action(id: "sentenceSent") { _ in edit(.sentenceSent) }
                ),
                isSending: isReading
            )
        )
    }

    private static func form(
        _ state: State,
        context: PresentationContext,
        edit: @escaping @MainActor (Action) -> Void,
        delete: any Executable<Void>
    ) -> TaskFormDataModel {
        let locale = context.locale
        let task = state.task

        return TaskFormDataModel(
            icon: TextFieldDataModel(
                title: localized("Icon", locale),
                text: task.icon,
                accessibilityIdentifier: "taskIcon",
                onChange: TonyUIModels.Action(id: "iconChanged") { edit(.iconChanged($0)) }
            ),
            name: TextFieldDataModel(
                title: localized("Name", locale),
                text: task.name,
                accessibilityIdentifier: "taskName",
                onChange: TonyUIModels.Action(id: "nameChanged") { edit(.nameChanged($0)) }
            ),
            scheduleHeader: "",
            repeats: RepeatsDataModel(menu: placeholderMenu),
            deadline: DeadlineDataModel(toggle: placeholderToggle),
            whenItFitsHeader: "",
            location: placeholderMenu,
            timeOfDay: MultiMenuRowDataModel(title: "", value: "", none: placeholderToggle, items: []),
            weather: WeatherDataModel(toggle: placeholderToggle, conditions: []),
            subtasks: subtasks(state, locale: locale, edit: edit),
            more: MoreDataModel(disclosure: DisclosureDataModel(title: "", value: "", isExpanded: false, toggle: placeholderAction)),
            delete: state.isNew
                ? nil
                : ButtonDataModel(title: localized("Delete task", locale), role: .destructive, accessibilityIdentifier: "deleteTask", action: delete)
        )
    }

    // The inline controls are not built yet: these stand in for them.
    private static var placeholderAction: TonyUIModels.Action<NoParameters, Bool> {
        TonyUIModels.Action(id: "placeholder") { _ in }
    }

    private static var placeholderToggle: ToggleDataModel {
        ToggleDataModel(id: "", title: "", isOn: false, onChange: placeholderAction)
    }

    private static var placeholderMenu: MenuRowDataModel {
        MenuRowDataModel(
            title: "",
            value: "",
            choices: PickerDataModel(title: "", options: [], selectedID: "", onSelect: TonyUIModels.Action<NoParameters, String>(id: "placeholder") { _ in })
        )
    }

    // MARK: Sub tasks

    static let durationChoices = [5, 10, 15, 20, 30, 45, 60, 90, 120, 180, 240, 360, 480]

    private static func subtasks(_ state: State, locale: Locale, edit: @escaping @MainActor (Action) -> Void) -> SubtasksSectionDataModel {
        let steps = state.task.steps
        let namePrompt = state.trimmedName.isEmpty ? localized("Sub task", locale) : state.trimmedName

        return SubtasksSectionDataModel(
            header: localized("Sub tasks", locale),
            subtasks: steps.map { step in
                let isLast = step.id == steps.last?.id
                return SubtaskDataModel(
                    id: step.id,
                    name: TextFieldDataModel(
                        title: localized("Sub task", locale),
                        text: step.name,
                        prompt: namePrompt,
                        onChange: TonyUIModels.Action(id: "stepNameChanged", parameters: step.id) { id, name in edit(.stepNameChanged(id: id, name: name)) }
                    ),
                    duration: durationPicker(step.duration, locale: locale, onSelect: TonyUIModels.Action(id: "stepMinutesChanged", parameters: step.id) { id, minutes in
                        Int(minutes).map { edit(.stepMinutesChanged(id: id, minutes: $0)) }
                    }),
                    wait: isLast ? nil : waitPicker(step.minimumGapToNextStep, locale: locale, onSelect: TonyUIModels.Action(id: "waitMinutesChanged", parameters: step.id) { id, minutes in
                        Int(minutes).map { edit(.waitMinutesChanged(id: id, minutes: $0)) }
                    })
                )
            },
            add: ButtonDataModel(
                title: localized("Add a sub task", locale),
                systemImage: "plus",
                accessibilityIdentifier: "addSubtask",
                action: TonyUIModels.Action(id: "stepAdded") { _ in edit(.stepAdded(id: UUID())) }
            ),
            canDelete: steps.count > 1,
            move: TonyUIModels.Action(id: "stepsMoved") { move in edit(.stepsMoved(from: move.source, to: move.destination)) },
            delete: TonyUIModels.Action(id: "stepsDeleted") { edit(.stepsDeleted($0)) }
        )
    }

    /// No wait, then the same durations as a sub task.
    private static func waitPicker(_ wait: TimeInterval, locale: Locale, onSelect: any Executable<String>) -> PickerDataModel {
        var picker = durationPicker(wait, locale: locale, onSelect: onSelect)
        picker.title = localized("then wait", locale)
        picker.options = [.init(id: "0", title: localized("No wait", locale))] + picker.options.filter { $0.id != "0" }
        return picker
    }

    private static func durationPicker(_ duration: TimeInterval, locale: Locale, onSelect: any Executable<String>) -> PickerDataModel {
        let minutes = Int(duration / 60)
        return PickerDataModel(
            title: localized("Duration", locale),
            options: Set(durationChoices + [minutes]).sorted().map { .init(id: String($0), title: durationText(minutes: $0, locale: locale)) },
            selectedID: String(minutes),
            onSelect: onSelect
        )
    }

    /// "45 min", "1 hr 30 min".
    static func durationText(minutes: Int, locale: Locale) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated).locale(locale))
    }
}

extension TaskEditor {
    /// Asks the catalogue for the steps of a task with this name, once typing has paused. Nil when typing went on.
    static func suggestSteps(
        forName name: String,
        catalog: (any TaskCatalog)?,
        locale: Locale,
        after delay: Duration
    ) async -> Action? {
        do {
            try await Task.sleep(for: delay)
        } catch {
            return nil
        }
        guard !name.isEmpty, let catalog else {
            return .stepsSuggested(forName: name, steps: nil)
        }
        let template = try? await catalog.template(forTaskNamed: name, locale: locale)
        return .stepsSuggested(forName: name, steps: template?.steps.map { $0.step(id: UUID()) }, effort: template?.effort)
    }
}
