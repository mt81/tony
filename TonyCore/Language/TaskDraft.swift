import Foundation

/// A task as read from one sentence. It fills the task form; nothing is saved before the user confirms.
public struct TaskDraft: Sendable, Hashable {
    public var name: String
    /// One emoji; nil when the sentence gave none.
    public var icon: String? = nil
    public var cadence: Cadence?
    public var requirements: Requirements = Requirements()
    /// The parts of a task done in several steps, in order, with the waits between them; empty for a task done in one go.
    public var subtasks: [StepTemplate] = []
    public var deadline: Date? = nil
    /// The effort the sentence makes clear; the rest is left to the catalogue.
    public var effort: EffortReading = EffortReading()

    public init(
        name: String,
        icon: String? = nil,
        cadence: Cadence?,
        requirements: Requirements = Requirements(),
        subtasks: [StepTemplate] = [],
        deadline: Date? = nil,
        effort: EffortReading = EffortReading()
    ) {
        self.name = name
        self.icon = icon
        self.cadence = cadence
        self.requirements = requirements
        self.subtasks = subtasks
        self.deadline = deadline
        self.effort = effort
    }

    public var schedule: Schedule {
        if let cadence { return .repeating(cadence) }
        return .onceBetween(start: nil, end: deadline)
    }
}

/// What the model read in a sentence, before it is checked and dated.
public struct TaskReading: Sendable, Hashable {
    public var name: String
    public var icon: String = ""
    public var cadence: Cadence? = nil
    public var requirements: Requirements = Requirements()
    public var subtasks: [StepTemplate] = []
    /// The day it must happen by, as calendar fields; nil when it has none.
    public var deadline: DateComponents? = nil
    public var effort: EffortReading = EffortReading()

    public init(
        name: String,
        icon: String = "",
        cadence: Cadence? = nil,
        requirements: Requirements = Requirements(),
        subtasks: [StepTemplate] = [],
        deadline: DateComponents? = nil,
        effort: EffortReading = EffortReading()
    ) {
        self.name = name
        self.icon = icon
        self.cadence = cadence
        self.requirements = requirements
        self.subtasks = subtasks
        self.deadline = deadline
        self.effort = effort
    }
}

/// Reads a sentence as a task. The rules read the cadence; the model reads everything else, and the cadence when the rules find none.
/// What the model answers is checked, and the rules' draft stands when it cannot answer or answers something the form cannot show.
public enum TaskSentenceParser {
    public static func draft(
        from sentence: String,
        locale: Locale,
        instructions: String,
        service: (any LanguageService)?,
        now: Date,
        calendar: Calendar
    ) async -> TaskDraft {
        let byRules = CadenceRules.draft(from: sentence, locale: locale)
        guard
            let reading = try? await service?.taskReading(instructions: instructions, sentence: sentence),
            isValid(reading, for: sentence)
        else {
            return byRules
        }
        let today = calendar.startOfDay(for: now)
        let cadence = byRules.cadence ?? reading.cadence
        var requirements = reading.requirements
        if !byRules.requirements.weekdays.isEmpty {
            requirements.weekdays = byRules.requirements.weekdays
        }
        var subtasks = reading.subtasks.filter(isSensible)
        if let last = subtasks.indices.last {
            subtasks[last].minimumGapToNextStep = 0
        }

        return TaskDraft(
            name: reading.name.trimmingCharacters(in: .whitespacesAndNewlines),
            icon: emoji(reading.icon),
            cadence: cadence,
            requirements: requirements,
            subtasks: subtasks.count > 1 ? subtasks : [],
            deadline: reading.deadline.flatMap { firstDay(matching: $0, onOrAfter: today, calendar: calendar) },
            effort: reading.effort
        )
    }

    /// The name must come from the sentence, and the cadence must be one the form can show.
    public static func isValid(_ reading: TaskReading, for sentence: String) -> Bool {
        let name = reading.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, sentence.range(of: name, options: [.caseInsensitive, .diacriticInsensitive]) != nil else {
            return false
        }
        return reading.cadence?.isSensible ?? true
    }

    /// The first day from `day` whose fields match; `day` itself when there are none.
    static func firstDay(matching fields: DateComponents, onOrAfter day: Date, calendar: Calendar) -> Date? {
        var fields = fields
        fields.calendar = nil
        fields.timeZone = nil
        let isEmpty = fields.month == nil && fields.day == nil && fields.weekday == nil
        if isEmpty || calendar.date(day, matchesComponents: fields) {
            return day
        }
        return calendar.nextDate(after: day, matching: fields, matchingPolicy: .previousTimePreservingSmallerComponents)
            .map { calendar.startOfDay(for: $0) }
    }

    private static func isSensible(_ subtask: StepTemplate) -> Bool {
        !subtask.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (5 * 60...8 * 3600).contains(subtask.duration)
    }

    private static func emoji(_ text: String) -> String? {
        guard let first = text.trimmingCharacters(in: .whitespaces).first,
              first.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation }) else {
            return nil
        }
        return String(first)
    }
}

/// Reads a description of the user's week with the model. There are no rules behind it: when the model
/// cannot answer or answers something impossible, the result is nil and the form stays as it was.
public enum RoutineParser {
    public static func routine(
        from description: String,
        instructions: String,
        service: (any LanguageService)?
    ) async -> Routine? {
        guard let routine = try? await service?.routine(instructions: instructions, description: description), isValid(routine) else {
            return nil
        }
        return routine
    }

    public static func isValid(_ routine: Routine) -> Bool {
        func minutes(_ time: DateComponents) -> Int? {
            guard let hour = time.hour, let minute = time.minute, (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
            return hour * 60 + minute
        }
        guard
            let workStart = minutes(routine.workStart),
            let workEnd = minutes(routine.workEnd),
            minutes(routine.wakeTime) != nil,
            minutes(routine.bedtime) != nil
        else {
            return false
        }
        return workStart < workEnd && routine.homeDays.isDisjoint(with: routine.officeDays)
    }
}
