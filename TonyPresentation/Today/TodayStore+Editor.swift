import Foundation
import TonyCore

/// The task form: its edits, its lookups and its save.
extension TodayStore {
    func edit(_ action: TaskEditor.Action) {
        guard var editor = state.editor else { return }
        let effects = TaskEditor.reduce(&editor, action)
        state.editor = editor
        for effect in effects {
            editorWork?.cancel()
            editorWork = Task { [weak self] in
                await self?.run(effect)
            }
        }
    }

    func cancelEditing() {
        editorWork?.cancel()
        state.editor = nil
    }

    func saveEditor() async {
        guard let editor = state.editor, editor.isValid else { return }
        editorWork?.cancel()
        state.editor = nil
        do {
            try await repository.save(editor.editedTask)
        } catch {
            state.failure = .task
            return
        }
        await coordinator.tasksChanged()
        await show(await coordinator.current)
    }

    private func run(_ effect: TaskEditor.Effect) async {
        let action: TaskEditor.Action? =
            switch effect {
            case .suggestSteps(let name):
                await TaskEditor.suggestSteps(forName: name, catalog: catalog, locale: locale, after: suggestionDelay)
            case .read(let sentence, let now):
                await TaskEditor.read(sentence: sentence, now: now, calendar: calendar, locale: locale, service: languageService)
            }
        guard !Task.isCancelled, let action else { return }
        edit(action)
    }
}
