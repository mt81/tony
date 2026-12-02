import Foundation
import TonyCore

extension TaskEditor {
    public struct State: Sendable, Equatable {
        public var task: TonyTask
        public var isNew: Bool
        public var stage: Stage
        /// The sentence typed in the composer.
        public var sentence: String
        public var today: Date
        /// What an interval counts from, kept while the user tries other choices.
        public var countedFrom: Cadence.Anchor
        /// The schedule of the type that is not showing, kept while the user tries the other.
        public var otherSchedule: Schedule
        /// The weekly target, kept while the goal is daily.
        public var weeklyTarget: Int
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
            countedFrom = task.cadence?.countedFrom ?? .lastCompletion
            otherSchedule = TaskEditor.otherSchedule(for: task.schedule)
            weeklyTarget = 1
            if case .goal(let goal) = task.schedule, goal.period == .week {
                weeklyTarget = goal.target
            }
            isCustom = false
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

        public var type: TaskType {
            task.kind == .goal ? .goal : .task
        }

        /// The most a goal asks for in a period: once a day, or a session on each allowed day in a week.
        public func maximumTarget(for period: Goal.Period) -> Int {
            period == .day ? 1 : allowedDayCount
        }

        /// The days the task allows, seven when it has no limit.
        public var allowedDayCount: Int {
            task.requirements.weekdays.isEmpty ? 7 : task.requirements.weekdays.count
        }

        /// The goal when the task is one.
        public var goal: Goal? {
            if case .goal(let goal) = task.schedule { goal } else { nil }
        }

        /// Only a task that repeats never has a deadline.
        public var canHaveDeadline: Bool {
            if case .once = task.schedule { true } else { false }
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

        mutating func applyReadEffort() {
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
            case .once, .rest, .goal: .never
            case .repeating(let cadence):
                switch (cadence.interval.count, cadence.interval.unit) {
                case (1, .day): task.requirements.weekdays == TaskEditor.workweek ? .weekdays : .everyDay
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

        mutating func setInterval(_ interval: Cadence.Interval) {
            task.schedule = .repeating(Cadence(interval: interval, countedFrom: countedFrom))
        }
    }

    static func otherSchedule(for schedule: Schedule) -> Schedule {
        if case .goal = schedule { .repeating(.every(1, .week)) } else { .goal(Goal(target: 1, period: .week)) }
    }
}

extension TaskEditor.State {
    mutating func setType(_ newType: TaskEditor.TaskType) {
        guard newType != type else { return }
        (task.schedule, otherSchedule) = (otherSchedule, task.schedule)
    }

    mutating func setTarget(_ target: Int) {
        guard case .goal(let goal) = task.schedule else { return }
        let target = min(max(target, 1), maximumTarget(for: goal.period))
        task.schedule = .goal(Goal(target: target, period: goal.period))
        if goal.period == .week {
            weeklyTarget = target
        }
    }

    mutating func setPeriod(_ period: Goal.Period) {
        guard case .goal(let goal) = task.schedule, goal.period != period else { return }
        if goal.period == .week {
            weeklyTarget = goal.target
        }
        task.schedule = .goal(Goal(target: period == .day ? 1 : weeklyTarget, period: period))
    }

    /// Turning off the last day turns all on; all seven on is no limit.
    mutating func toggleDay(_ day: Locale.Weekday, isOn: Bool) {
        var days = task.requirements.weekdays.isEmpty ? TaskEditor.allWeekdays : task.requirements.weekdays
        if isOn {
            days.insert(day)
        } else {
            days.remove(day)
        }
        task.requirements.weekdays = days.count == 7 ? [] : days
        fitGoalsToDays()
    }

    /// A goal never asks for more sessions than it has days.
    private mutating func fitGoalsToDays() {
        let days = task.requirements.weekdays
        if case .goal(let goal) = task.schedule {
            task.schedule = .goal(goal.lowered(toFit: days))
        }
        if case .goal(let goal) = otherSchedule {
            otherSchedule = .goal(goal.lowered(toFit: days))
        }
        weeklyTarget = min(weeklyTarget, allowedDayCount)
    }
}
