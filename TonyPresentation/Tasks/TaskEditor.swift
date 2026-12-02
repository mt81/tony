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
        case stepsSuggested(forName: String, steps: [Step]?, effort: Effort? = nil)
        case physicalEffortChanged(Effort.Physical)
        case mentalEffortChanged(Effort.Mental)
        case feelingChanged(Effort.Feeling)
    }

    public enum Effect: Sendable, Equatable {
        case read(sentence: String, now: Date)
        case suggestSteps(forName: String)
    }

    static let workweek: Set<Locale.Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]
    static let allWeekdays: Set<Locale.Weekday> = workweek.union([.saturday, .sunday])

    public static func reduce(_ state: inout State, _ action: Action) -> [Effect] {
        switch action {
        case .sentenceChanged(let sentence):
            // The composer grows over several lines, so return types a line break: it sends instead.
            guard sentence.contains(where: \.isNewline) else {
                state.sentence = sentence
                break
            }
            state.sentence = String(sentence.filter { !$0.isNewline })
            return reduce(&state, .sentenceSent)
        case .sentenceSent:
            guard state.stage == .composing, !state.trimmedSentence.isEmpty else { break }
            state.stage = .reading
            return [.read(sentence: state.trimmedSentence, now: state.today)]
        case .sentenceRead(let draft, let stepIDs):
            guard state.stage == .reading else { break }
            return fill(&state, with: draft, stepIDs: stepIDs)
        case .nameChanged(let name):
            // The name field grows over several lines; a name stays on one.
            state.task.name = String(name.filter { !$0.isNewline })
            return state.isNew && state.stepsAreUntouched ? [.suggestSteps(forName: state.trimmedName)] : []
        case .iconChanged(let text):
            // The field shows one emoji: what is typed after it replaces it, and clearing it keeps it.
            if let picked = text.last {
                state.task.icon = String(picked)
            }
        case .repeatsChanged(let repeats):
            apply(repeats, to: &state)
        case .typeChanged(let type):
            state.setType(type)
        case .targetChanged(let target):
            state.setTarget(target)
        case .periodChanged(let period):
            state.setPeriod(period)
        case .dayToggled(let day, let isOn):
            state.toggleDay(day, isOn: isOn)
        case .customUnitChanged(let unit):
            let count = state.task.cadence?.interval.count ?? 1
            state.setInterval(Cadence.Interval(count: min(count, unit.maximumCount), unit: unit))
        case .intervalCountChanged(let count):
            guard let interval = state.task.cadence?.interval else { break }
            state.setInterval(Cadence.Interval(count: count, unit: interval.unit))
        case .countedFromChanged(let isFixed):
            state.countedFrom = isFixed ? .schedule(from: state.today) : .lastCompletion
            if let interval = state.task.cadence?.interval {
                state.setInterval(interval)
            }
        case .scheduleStartChanged(let date):
            state.countedFrom = .schedule(from: date)
            if let interval = state.task.cadence?.interval {
                state.setInterval(interval)
            }
        case .deadlineToggled(let isOn):
            state.hasDeadline = isOn
        case .deadlineChanged(let date):
            state.deadline = date
        case .locationChanged(let location):
            state.task.requirements.location = location
        case .windowToggled(let window, let isOn):
            if let window {
                state.task.requirements.windows.set(window, isOn)
            } else if isOn {
                state.task.requirements.windows = []
            }
        case .weatherSwitched(let isOn):
            state.picksWeather = isOn
            if !isOn {
                state.task.requirements.neededWeather = []
            }
        case .moreExpandedChanged(let isExpanded):
            state.isMoreExpanded = isExpanded
        case .weatherToggled(let condition, let isOn):
            state.task.requirements.neededWeather.set(condition, isOn)
        case .stepNameChanged(let id, let name):
            state.updateStep(id) { $0.name = name }
        case .stepMinutesChanged(let id, let minutes):
            state.updateStep(id) { $0.duration = TimeInterval(minutes * 60) }
        case .stepAdded(let id):
            state.task.steps.append(Step(id: id, name: "", duration: 30 * 60))
        case .stepsMoved(let source, let destination):
            state.task.steps.move(fromOffsets: source, toOffset: destination)
        case .stepsDeleted(let offsets):
            if state.task.steps.count > offsets.count {
                state.task.steps.remove(atOffsets: offsets)
            }
        case .waitMinutesChanged(let id, let minutes):
            state.updateStep(id) { $0.minimumGapToNextStep = TimeInterval(minutes * 60) }
        case .stepsSuggested(let name, let steps, let effort):
            guard state.isNew, name == state.trimmedName else { break }
            state.catalogueEffort = effort
            state.applyReadEffort()
            guard state.stepsAreUntouched else { break }
            if let steps, !steps.isEmpty {
                state.task.steps = steps
                state.suggestedSteps = steps
            } else {
                state.task.steps = state.initialSteps
                state.suggestedSteps = nil
            }
        case .physicalEffortChanged(let physical):
            state.effortIsTouched = true
            state.task.effort.physical = physical
        case .mentalEffortChanged(let mental):
            state.effortIsTouched = true
            state.task.effort.mental = mental
        case .feelingChanged(let feeling):
            state.effortIsTouched = true
            state.task.effort.feeling = feeling
        }
        return []
    }

    private static func apply(_ repeats: Repeats, to state: inout State) {
        if state.repeats == .weekdays, repeats != .weekdays {
            state.task.requirements.weekdays = []
        }
        state.isCustom = repeats == .custom
        switch repeats {
        case .never: state.task.schedule = .once(deadline: nil)
        case .everyDay: state.setInterval(Cadence.Interval(count: 1, unit: .day))
        case .weekdays:
            state.setInterval(Cadence.Interval(count: 1, unit: .day))
            state.task.requirements.weekdays = workweek
        case .everyWeek: state.setInterval(Cadence.Interval(count: 1, unit: .week))
        case .everyTwoWeeks: state.setInterval(Cadence.Interval(count: 2, unit: .week))
        case .everyMonth: state.setInterval(Cadence.Interval(count: 1, unit: .month))
        case .everyYear: state.setInterval(Cadence.Interval(count: 1, unit: .year))
        case .custom:
            // Custom starts from what is there; from never, it starts every 2 days.
            if state.task.cadence == nil {
                state.setInterval(Cadence.Interval(count: 2, unit: .day))
            }
        }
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

extension TaskEditor.State {
    fileprivate mutating func updateStep(_ id: UUID, _ change: (inout Step) -> Void) {
        guard let index = task.steps.firstIndex(where: { $0.id == id }) else { return }
        change(&task.steps[index])
    }
}

extension Set {
    fileprivate mutating func set(_ element: Element, _ isMember: Bool) {
        if isMember {
            insert(element)
        } else {
            remove(element)
        }
    }
}
