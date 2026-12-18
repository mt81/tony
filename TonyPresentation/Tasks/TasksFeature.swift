import Foundation
import TonyCore
import TonyUIModels

/// The Tasks tab: the two lists, reordering, deleting, and the task form.
public enum TasksFeature: Feature {
    public struct State: Sendable, Equatable {
        public var tasks: [TonyTask] = []
        var history = TaskHistory(log: [], scheduled: [])
        public var editor: TaskEditor.State?
        var hasFailed = false

        public init() {}
    }

    public enum Action: Sendable, Equatable {
        case appeared
        case loaded(tasks: [TonyTask], history: TaskHistory)
        case failed
        case alertDismissed
        case addTapped(id: UUID, stepID: UUID, now: Date)
        case rowTapped(id: UUID, now: Date)
        case moved(group: Group, from: IndexSet, to: Int)
        case deleteTapped(id: UUID)
        case doneTapped(id: UUID)
        case editor(TaskEditor.Action)
        case editorCancelled
        case editorSaved
        case editorDeleted
    }

    public enum Effect: Sendable, Equatable {
        case load
        case save(TonyTask)
        case delete(id: UUID)
        case markDone(id: UUID)
        case reorder([UUID])
        case editor(TaskEditor.Effect)
    }

    public struct Environment: Sendable {
        public var repository: any Repository
        public var catalog: (any TaskCatalog)?
        /// Reads the sentence a new task is typed in, with the rules; nil when there is no model.
        public var languageService: (any LanguageService)? = nil
        /// The language the catalogue answers in and sentences are read in.
        public var locale: Locale
        public var calendar: Calendar
        /// How long typing must pause before the catalogue is asked.
        public var suggestionDelay: Duration = .milliseconds(400)
        /// Told when the tasks change, so the next days are planned again; nil when nothing follows the plan.
        public var coordinator: SchedulerCoordinator? = nil

        public init(
            repository: any Repository,
            catalog: (any TaskCatalog)?,
            languageService: (any LanguageService)? = nil,
            locale: Locale,
            calendar: Calendar,
            suggestionDelay: Duration = .milliseconds(400),
            coordinator: SchedulerCoordinator? = nil
        ) {
            self.repository = repository
            self.catalog = catalog
            self.languageService = languageService
            self.locale = locale
            self.calendar = calendar
            self.suggestionDelay = suggestionDelay
            self.coordinator = coordinator
        }
    }

    /// The lists the tasks are shown in.
    public enum Group: String, Sendable, Hashable, CaseIterable {
        case recurring
        case oneTime

        init(_ task: TonyTask) {
            self = task.cadence == nil ? .oneTime : .recurring
        }
    }

    // MARK: Reducer

    public static func reduce(_ state: inout State, _ action: Action) -> [Effect] {
        switch action {
        case .appeared:
            return [.load]
        case .loaded(let tasks, let history):
            state.tasks = tasks
            state.history = history
        case .failed:
            state.hasFailed = true
        case .alertDismissed:
            state.hasFailed = false
        case .addTapped(let id, let stepID, let now):
            state.editor = .newTask(id: id, stepID: stepID, now: now)
        case .rowTapped(let id, let now):
            if let task = state.tasks.first(where: { $0.id == id }) {
                state.editor = TaskEditor.State(task: task, isNew: false, today: now)
            }
        case .moved(let group, let source, let destination):
            let positions = state.tasks.indices.filter { Group(state.tasks[$0]) == group }
            var reordered = positions.map { state.tasks[$0] }
            reordered.move(fromOffsets: source, toOffset: destination)
            for (position, task) in zip(positions, reordered) {
                state.tasks[position] = task
            }
            return [.reorder(reordered.map(\.id))]
        case .deleteTapped(let id):
            state.tasks.removeAll { $0.id == id }
            return [.delete(id: id)]
        case .doneTapped(let id):
            return [.markDone(id: id)]
        case .editor(let editorAction):
            guard var editor = state.editor else { break }
            let effects = TaskEditor.reduce(&editor, editorAction)
            state.editor = editor
            return effects.map(Effect.editor)
        case .editorCancelled:
            state.editor = nil
        case .editorSaved:
            guard let editor = state.editor, editor.isValid else { break }
            let task = editor.editedTask
            if let index = state.tasks.firstIndex(where: { $0.id == task.id }) {
                state.tasks[index] = task
            } else {
                state.tasks.append(task)
            }
            state.editor = nil
            return [.save(task)]
        case .editorDeleted:
            guard let id = state.editor?.task.id else { break }
            state.tasks.removeAll { $0.id == id }
            state.editor = nil
            return [.delete(id: id)]
        }
        return []
    }

    // MARK: Effects

    public static func run(_ effect: Effect, in environment: Environment) async -> Action? {
        let repository = environment.repository
        switch effect {
        case .load:
            return await load(from: repository)
        case .save(let task):
            return await change(repository, coordinator: environment.coordinator) { try await repository.save(task) }
        case .delete(let id):
            return await change(repository, coordinator: environment.coordinator) { try await repository.deleteTask(id: id) }
        case .markDone(let id):
            guard let coordinator = environment.coordinator else { return nil }
            do {
                try await coordinator.markDone(id)
            } catch {
                return .failed
            }
            return await load(from: repository)
        case .reorder(let orderedIDs):
            return await change(repository, coordinator: environment.coordinator) { try await repository.reorderTasks(orderedIDs) }
        case .editor(.suggestSteps(let name)):
            let action = await TaskEditor.suggestSteps(
                forName: name,
                catalog: environment.catalog,
                locale: environment.locale,
                after: environment.suggestionDelay
            )
            return action.map { .editor($0) }
        case .editor(.read(let sentence, let now)):
            let action = await TaskEditor.read(
                sentence: sentence,
                now: now,
                calendar: environment.calendar,
                locale: environment.locale,
                service: environment.languageService
            )
            return .editor(action)
        }
    }

    public static func cancellationKey(for effect: Effect) -> String? {
        if case .editor = effect { "editor" } else { nil }
    }

    /// Applies a change, then reads everything back so the screen shows what the store holds.
    private static func change(_ repository: any Repository, coordinator: SchedulerCoordinator?, _ change: () async throws -> Void) async -> Action {
        do {
            try await change()
        } catch {
            return .failed
        }
        await coordinator?.tasksChanged()
        return await load(from: repository)
    }

    private static func load(from repository: any Repository) async -> Action {
        do {
            let history = TaskHistory(log: try await repository.taskLog(), scheduled: try await repository.schedulerTasks())
            return .loaded(tasks: try await repository.tasks(), history: history)
        } catch {
            return .failed
        }
    }
}
