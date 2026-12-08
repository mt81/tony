import Foundation
import TonyCore

/// The task form. A new task starts from a sentence the user types; the form then shows what Tony read, to review.
/// The feature that shows it (Tasks, Today) saves the task, reads the sentence and looks up the steps.
public enum TaskEditor {
    public enum Stage: Sendable, Equatable {
        /// The user types the task in one sentence.
        case composing
        /// The sentence is being read.
        case reading
        /// The form shows the task, to review and change.
        case reviewing
    }

    /// The choices of the Repeats list. `custom` is any other cadence.
    public enum Repeats: String, Sendable, CaseIterable {
        case never
        case everyDay
        case weekdays
        case everyWeek
        case everyTwoWeeks
        case everyMonth
        case everyYear
        case custom
    }

    /// The two kinds of the Type row.
    public enum TaskType: String, Sendable, CaseIterable {
        case task
        case goal
    }

    public enum Action: Sendable, Equatable {
        case sentenceChanged(String)
        case sentenceSent
        /// What Tony read in the sentence.
        case sentenceRead(TaskDraft, stepIDs: [UUID])
        case nameChanged(String)
        case iconChanged(String)
        case repeatsChanged(Repeats)
        case typeChanged(TaskType)
        case targetChanged(Int)
        case periodChanged(Goal.Period)
        case dayToggled(Locale.Weekday, isOn: Bool)
        case customUnitChanged(Cadence.Interval.Unit)
        case intervalCountChanged(Int)
        case countedFromChanged(isFixed: Bool)
        case scheduleStartChanged(Date)
        case deadlineToggled(Bool)
        case deadlineChanged(Date)
        case locationChanged(Location?)
        /// A time of day turned on or off; nil is "Any time", which clears them.
        case windowToggled(Window?, isOn: Bool)
        /// The weather switch: off clears the conditions.
        case weatherSwitched(Bool)
        case weatherToggled(WeatherCondition, isOn: Bool)
        case moreExpandedChanged(Bool)
        case stepNameChanged(id: UUID, name: String)
        case stepMinutesChanged(id: UUID, minutes: Int)
        case stepAdded(id: UUID)
        case stepsMoved(from: IndexSet, to: Int)
        case stepsDeleted(IndexSet)
        case waitMinutesChanged(id: UUID, minutes: Int)
        /// The catalogue's answer for a name; nil when it does not know it.
        case stepsSuggested(forName: String, steps: [Subtask]?, effort: Effort? = nil)
        case physicalEffortChanged(Effort.Physical)
        case mentalEffortChanged(Effort.Mental)
        case feelingChanged(Effort.Feeling)
    }

    public enum Effect: Sendable, Equatable {
        case read(sentence: String, now: Date)
        case suggestSteps(forName: String)
    }

    /// Fills a new task's form with what was read in the sentence, and shows the form.
    /// Sub tasks the sentence gave stand, with these ids; otherwise the catalogue is asked for the steps.
    static func fill(_ state: inout State, with draft: TaskDraft, stepIDs: [UUID]) -> [Effect] {
        state.stage = .reviewing
        state.task.schedule = draft.schedule
        state.task.requirements = draft.requirements
        state.otherSchedule = TaskEditor.otherSchedule(for: draft.schedule)
        state.isCustom = state.preset == .custom
        if let cadence = draft.cadence {
            state.countedFrom = cadence.countedFrom
        }
        if let goal = draft.goal, goal.period == .week {
            state.weeklyTarget = goal.target
        }
        state.task.icon = draft.icon ?? state.task.icon
        state.picksWeather = !draft.requirements.neededWeather.isEmpty
        state.readEffort = draft.effort
        state.applyReadEffort()
        if let deadline = draft.deadline {
            state.hasDeadline = true
            state.deadline = deadline
        }
        if !draft.subtasks.isEmpty, draft.subtasks.count == stepIDs.count {
            state.task.name = draft.name
            state.task.steps = zip(draft.subtasks, stepIDs).map { $0.step(id: $1) }
            state.initialSteps = state.task.steps
            return []
        }
        return reduce(&state, .nameChanged(draft.name))
    }
}

extension TaskEditor {
    /// Reads the sentence the user typed: the rules, then the model when there is one.
    static func read(
        sentence: String,
        now: Date,
        calendar: Calendar,
        locale: Locale,
        service: (any LanguageService)?
    ) async -> Action {
        let draft = await TaskSentenceParser.draft(
            from: sentence,
            locale: locale,
            instructions: ModelInstructions.task(locale, now: now, calendar: calendar),
            service: service,
            now: now,
            calendar: calendar
        )
        return .sentenceRead(draft, stepIDs: draft.subtasks.map { _ in UUID() })
    }
}
