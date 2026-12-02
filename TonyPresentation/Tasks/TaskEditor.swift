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
        case timesAWeek
        case custom
    }

    /// The two kinds of the Type row.
    public enum TaskType: String, Sendable, CaseIterable {
        case task
        case goal
    }

    public struct State: Sendable, Equatable {
        public var task: TonyTask
        public var isNew: Bool
        public var stage: Stage
        /// The sentence typed in the composer.
        public var sentence: String
        public var today: Date
        /// What an interval counts from, kept while the user tries other choices.
        public var countedFrom: Cadence.Anchor
        /// The weekly goal, kept while the user tries other choices.
        public var timesPerWeek: Int
        /// Custom was picked, so its choices show even when they match a preset.
        public var isCustom: Bool
        public var hasDeadline: Bool
        public var deadline: Date
        /// The weather switch is on, so its conditions show, even while none is picked.
        public var picksWeather: Bool
        public var isMoreExpanded: Bool
        /// The steps the task started with, which the catalogue may replace while they are untouched.
        public var initialSteps: [Step]
        public var suggestedSteps: [Step]?
        /// The effort the sentence made clear, and the catalogue's, which fills in the rest while the user has not set it.
        public var readEffort: EffortReading
        public var catalogueEffort: Effort?
        public var effortIsTouched: Bool

        /// An existing task opens on the form.
        public init(task: TonyTask, isNew: Bool, today: Date) {
            self.task = task
            self.isNew = isNew
            self.today = today
            stage = isNew ? .composing : .reviewing
            sentence = ""
            hasDeadline = task.mustHappenBy != nil
            deadline = task.mustHappenBy ?? today
            picksWeather = !task.requirements.neededWeather.isEmpty
            isMoreExpanded = false
            initialSteps = task.steps
            suggestedSteps = nil
            readEffort = EffortReading()
            catalogueEffort = nil
            effortIsTouched = false
            countedFrom = .lastCompletion
            timesPerWeek = 3
            isCustom = false
            switch task.schedule {
            case .repeating(let cadence): countedFrom = cadence.countedFrom
            case .goal(let goal): timesPerWeek = goal.target
            case .once, .rest: break
            }
            isCustom = preset == .custom
        }

        /// A blank task with the one step every task has, opening on the composer.
        public static func newTask(id: UUID, stepID: UUID, now: Date) -> State {
            let task = TonyTask(
                id: id,
                name: "",
                icon: "✅",
                schedule: .repeating(.every(1, .week)),
                rank: 0,
                steps: [Step(id: stepID, name: "", duration: 30 * 60)],
                createdAt: now
            )
            return State(task: task, isNew: true, today: now)
        }

        public var trimmedName: String {
            task.name.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        public var trimmedSentence: String {
            sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        public var isValid: Bool {
            stage == .reviewing && !trimmedName.isEmpty
        }

        public var stepsAreUntouched: Bool {
            task.steps == initialSteps || task.steps == suggestedSteps
        }

        /// Tony filled in the effort of a new task, from the sentence or the catalogue.
        public var effortWasRead: Bool {
            isNew && (!readEffort.isEmpty || catalogueEffort != nil)
        }

        fileprivate mutating func applyReadEffort() {
            if !effortIsTouched {
                task.effort = readEffort.filling(catalogueEffort ?? Effort())
            }
        }

        public var repeats: Repeats {
            isCustom ? .custom : preset
        }

        /// The choice the cadence matches; custom when it matches none.
        var preset: Repeats {
            switch task.schedule {
            case .once, .rest: .never
            case .goal: .timesAWeek
            case .repeating(let cadence):
                switch (cadence.interval.count, cadence.interval.unit) {
                case (1, .day) where !task.requirements.weekdays.isEmpty:
                    task.requirements.weekdays == TaskEditor.workweek ? .weekdays : .custom
                case (1, .day): .everyDay
                case (1, .week): .everyWeek
                case (2, .week): .everyTwoWeeks
                case (1, .month): .everyMonth
                case (1, .year): .everyYear
                default: .custom
                }
            }
        }

        /// The task as the form describes it: deadline folded in, unnamed steps named after the task, no wait after the last.
        public var editedTask: TonyTask {
            var edited = task
            edited.name = trimmedName
            if case .once = task.schedule {
                edited.schedule = .once(deadline: hasDeadline ? deadline : nil)
            }
            for index in edited.steps.indices where edited.steps[index].name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                edited.steps[index].name = trimmedName
            }
            if let last = edited.steps.indices.last {
                edited.steps[last].minimumGapToNextStep = 0
            }
            return edited
        }

        fileprivate mutating func setInterval(_ interval: Cadence.Interval) {
            task.schedule = .repeating(Cadence(interval: interval, countedFrom: countedFrom))
        }
    }

    public enum Action: Sendable, Equatable {
        case sentenceChanged(String)
        case sentenceSent
        /// What Tony read in the sentence.
        case sentenceRead(TaskDraft, stepIDs: [UUID])
        case nameChanged(String)
        case iconChanged(String)
        case repeatsChanged(Repeats)
        case timesPerWeekChanged(Int)
        case typeChanged(TaskType)
        case targetChanged(Int)
        case periodChanged(Goal.Period)
        case dayToggled(Locale.Weekday, isOn: Bool)
        case customUnitChanged(Cadence.Interval.Unit)
        case intervalCountChanged(Int)
        case weekdayToggled(Locale.Weekday, isOn: Bool)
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
        case .timesPerWeekChanged(let times):
            state.timesPerWeek = times
            state.task.schedule = .goal(Goal(target: times, period: .week))
        case .typeChanged, .targetChanged, .periodChanged, .dayToggled:
            break
        case .customUnitChanged(let unit):
            let count = state.task.cadence?.interval.count ?? 1
            state.setInterval(Cadence.Interval(count: min(count, unit.maximumCount), unit: unit))
        case .intervalCountChanged(let count):
            guard let interval = state.task.cadence?.interval else { break }
            state.setInterval(Cadence.Interval(count: count, unit: interval.unit))
        case .weekdayToggled(let weekday, let isOn):
            state.task.requirements.weekdays.set(weekday, isOn)
            if state.task.requirements.weekdays.isEmpty {
                state.setInterval(Cadence.Interval(count: 1, unit: .week))
            } else {
                state.setInterval(Cadence.Interval(count: 1, unit: .day))
            }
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
        case .timesAWeek: state.task.schedule = .goal(Goal(target: state.timesPerWeek, period: .week))
        case .custom:
            // Custom starts from what is there; from never or a weekly goal, it starts every 2 days.
            if state.task.cadence == nil || state.preset == .timesAWeek {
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
        state.isCustom = state.preset == .custom
        if let cadence = draft.cadence {
            state.countedFrom = cadence.countedFrom
        }
        if let goal = draft.goal {
            state.timesPerWeek = goal.target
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
