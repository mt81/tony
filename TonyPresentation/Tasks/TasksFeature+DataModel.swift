import Foundation
import TonyCore
import TonyUIModels

extension TasksFeature {
    @MainActor
    public static func dataModel(
        for state: State,
        context: PresentationContext,
        send: @escaping @MainActor (Action) -> Void
    ) -> TasksScreenDataModel {
        let locale = context.locale
        return TasksScreenDataModel(
            title: localized("Tasks", locale),
            sections: kinds.compactMap { kind in
                section(kind, state: state, context: context, send: send)
            },
            editor: state.editor.map { editor in
                TaskEditor.dataModel(
                    for: editor,
                    context: context,
                    edit: { send(.editor($0)) },
                    cancel: TonyUIModels.Action(id: "editorCancelled", parameters: Action.editorCancelled) { action, _ in send(action) },
                    save: TonyUIModels.Action(id: "editorSaved", parameters: Action.editorSaved) { action, _ in send(action) },
                    delete: TonyUIModels.Action(id: "editorDeleted", parameters: Action.editorDeleted) { action, _ in send(action) }
                )
            },
            dismissEditor: TonyUIModels.Action(id: "editorCancelled") { _ in send(.editorCancelled) },
            alert: state.hasFailed
                ? AlertDataModel(
                    title: localized("Your tasks could not be saved", locale),
                    dismiss: ButtonDataModel(
                        title: localized("OK", locale),
                        role: .cancel,
                        action: TonyUIModels.Action(id: "alertDismissed", parameters: Action.alertDismissed) { action, _ in send(action) }
                    )
                )
                : nil,
            onAppear: TonyUIModels.Action(id: "appeared") { _ in send(.appeared) }
        )
    }

    private static func section(
        _ kind: TonyTask.Kind,
        state: State,
        context: PresentationContext,
        send: @escaping @MainActor (Action) -> Void
    ) -> TaskSectionDataModel? {
        let tasks = state.tasks.filter { $0.kind == kind }
        guard !tasks.isEmpty else { return nil }
        let locale = context.locale
        let (title, hint): (String, String?) =
            switch kind {
            case .recurring: (localized("Recurring", locale), localized("Top matters most", locale))
            case .goal: (localized("Goals", locale), localized("Flexible days", locale))
            // Rest tasks are not listed.
            case .oneTime, .rest: (localized("One-time", locale), nil)
            }

        return TaskSectionDataModel(
            id: kind.rawValue,
            title: title,
            hint: hint,
            rows: tasks.map { task in
                let summary = TaskSummary(task: task, completions: state.completions, context: context)
                return TaskRowDataModel(
                    id: task.id,
                    icon: task.icon,
                    title: task.name,
                    subtitle: summary.subtitle,
                    status: ChipDataModel(title: summary.status, style: summary.isNeglected ? .warning : .neutral),
                    isNeglected: summary.isNeglected,
                    accessibilityIdentifier: "task-\(task.name)",
                    open: TonyUIModels.Action(id: "rowTapped", parameters: task.id) { id, _ in send(.rowTapped(id: id, now: Date())) },
                    done: ButtonDataModel(
                        title: localized("Done", locale),
                        systemImage: "checkmark",
                        action: TonyUIModels.Action(id: "doneTapped", parameters: Action.doneTapped(id: task.id)) { action, _ in send(action) }
                    ),
                    delete: ButtonDataModel(
                        title: localized("Delete", locale),
                        role: .destructive,
                        action: TonyUIModels.Action(id: "deleteTapped", parameters: Action.deleteTapped(id: task.id)) { action, _ in send(action) }
                    )
                )
            },
            move: TonyUIModels.Action(id: "moved", parameters: kind) { kind, move in send(.moved(kind: kind, from: move.source, to: move.destination)) }
        )
    }
}
