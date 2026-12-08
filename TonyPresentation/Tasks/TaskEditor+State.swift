import Foundation
import TonyCore

extension TaskEditor {
    public struct State: Sendable, Equatable {
        public var task: TonyTask
        var isNew: Bool
        public var stage: Stage
        /// The sentence typed in the composer.
        public var sentence: String
        public var today: Date
        /// Custom was picked, so its choices show even when they match a preset.
        var isCustom: Bool
        /// How a task done once is bound in time; kept while the user tries other occurrences.
        public var deadlineKind: DeadlineKind
        public var deadline: Date
        /// The weather switch is on, so its conditions show, even while none is picked.
        var picksWeather: Bool
        var isMoreExpanded: Bool
        /// The steps the task started with, which the catalogue may replace while they are untouched.
        var initialSteps: [Subtask]
        var suggestedSteps: [Subtask]?
        /// The effort the sentence made clear, and the catalogue's, which fills in the rest while the user has not set it.
        var readEffort: EffortReading
        var catalogueEffort: Effort?
        var effortIsTouched: Bool

        /// An existing task opens on the form.
        public init(task: TonyTask, isNew: Bool, today: Date) {
            self.task = task
            self.isNew = isNew
            self.today = today
            stage = isNew ? .composing : .reviewing
            sentence = ""
            deadlineKind = Self.deadlineKind(of: task.schedule)
            deadline = task.mustHappenBy ?? today
            picksWeather = !task.requirements.neededWeather.isEmpty
            isMoreExpanded = false
            initialSteps = task.steps
            suggestedSteps = nil
            readEffort = EffortReading()
            catalogueEffort = nil
            effortIsTouched = false
            isCustom = false
            isCustom = preset == .custom
        }

        /// A blank task with the one step every task has, opening on the composer.
        public static func newTask(id: UUID, stepID: UUID, now: Date) -> State {
            State(task: .newTask(id: id, stepID: stepID, now: now), isNew: true, today: now)
        }

        var trimmedName: String {
            task.name.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var trimmedSentence: String {
            sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        private static func deadlineKind(of schedule: Schedule) -> DeadlineKind {
            switch schedule {
            case .onceAt: .exactlyAt
            case .onceBetween(_, let end): end == nil ? .none : .anytimeBefore
            case .repeating: .none
            }
        }

        /// What a task done once is saved as: from now, with its deadline.
        var onceSchedule: Schedule {
            switch deadlineKind {
            case .none: .onceBetween(start: today, end: nil)
            case .exactlyAt: .onceAt(exactlyAt: deadline)
            case .anytimeBefore: .onceBetween(start: today, end: deadline)
            }
        }

        var isValid: Bool {
            stage == .reviewing && !trimmedName.isEmpty
        }

        var stepsAreUntouched: Bool {
            task.steps == initialSteps || task.steps == suggestedSteps
        }

        /// Tony filled in the effort of a new task, from the sentence or the catalogue.
        var effortWasRead: Bool {
            isNew && (!readEffort.isEmpty || catalogueEffort != nil)
        }

        mutating func applyReadEffort() {
            if !effortIsTouched {
                task.effort = readEffort.filling(catalogueEffort ?? Effort())
            }
        }

        public var occurrence: Occurrence {
            isCustom ? .custom : preset
        }

        /// The choice the cadence matches; custom when it matches none.
        var preset: Occurrence {
            switch task.schedule {
            case .onceBetween, .onceAt: .once
            case .repeating(let cadence):
                switch (cadence.interval.count, cadence.interval.unit) {
                case (1, .day): task.requirements.weekdays == Requirements.workweek ? .weekdays : .everyDay
                case (1, .week): .everyWeek
                case (2, .week): .everyTwoWeeks
                case (1, .month): .everyMonth
                case (1, .year): .everyYear
                default: .custom
                }
            }
        }

        /// The task as the form describes it: a task done once with its deadline, unnamed steps named after the task, no wait after the last.
        public var editedTask: TonyTask {
            var edited = task
            if edited.cadence == nil {
                edited.schedule = onceSchedule
            }
            return edited.finished(name: trimmedName)
        }

        mutating func setInterval(_ interval: Cadence.Interval) {
            task.schedule = .repeating(Cadence(interval: interval))
        }
    }
}

extension TaskEditor.State {
    /// Turning off the last day turns all on; all seven on is no limit.
    mutating func toggleDay(_ day: Locale.Weekday, isOn: Bool) {
        task.requirements.setWeekday(day, isOn: isOn)
    }
}
