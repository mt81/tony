import Foundation
import MemberwiseInit

/// The "Task" of the solution document. Named `TonyTask` so that Swift's own `Task` keeps its meaning.
@MemberwiseInit(.public)
public struct TonyTask: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var name: String
    public var icon: String
    public var schedule: Schedule
    public var rank: Int
    public var requirements: Requirements = Requirements()
    public var steps: [Subtask] = []
    public var createdAt: Date
    /// How hard the task is; a step's own effort wins over it.
    public var effort: Effort = Effort()
}

extension TonyTask {
    /// Where it is due by: the end of a one-time task's window, or the time of one at a set time.
    public var mustHappenBy: Date? {
        switch schedule {
        case .onceBetween(_, let end): end
        case .onceAt(let date): date
        case .repeating: nil
        }
    }

    public var cadence: Cadence? {
        if case .repeating(let cadence) = schedule { cadence } else { nil }
    }

    /// Only a one-time task can have a deadline.
    public var canHaveDeadline: Bool {
        cadence == nil
    }

    public var hasSeveralSteps: Bool {
        steps.count > 1
    }

    /// A task with a deadline cannot be refused for the day.
    public var canBeRefused: Bool {
        mustHappenBy == nil
    }

    /// A blank task with the one step every task has: weekly, with an icon.
    public static func newTask(id: UUID, stepID: UUID, now: Date) -> TonyTask {
        TonyTask(
            id: id,
            name: "",
            icon: "✅",
            schedule: .repeating(.every(1, .week)),
            rank: 0,
            steps: [.blank(id: stepID)],
            createdAt: now
        )
    }

    /// The task as saved from a form: named, unnamed steps named after it, and no wait after the last step.
    public func finished(name: String) -> TonyTask {
        var finished = self
        finished.name = name
        for index in finished.steps.indices where finished.steps[index].name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            finished.steps[index].name = name
        }
        if let last = finished.steps.indices.last {
            finished.steps[last].minimumGapToNextStep = 0
        }
        return finished
    }

    /// The place of the task in the list by rank, from 0.
    public func position(among tasks: [TonyTask]) -> Int {
        tasks.sorted { $0.rank < $1.rank }.firstIndex { $0.id == id } ?? 0
    }
}

extension TonyTask {
    /// Why a saved task is not read.
    public enum DecodingError: Error {
        /// A nap saved before rests were dropped; the store skips it.
        case rest
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, icon, schedule, rank, requirements, steps, createdAt, effort
    }

    /// The keys of tasks saved before `schedule` existed.
    private enum SavedKeys: String, CodingKey {
        case kind, cadence, mustHappenBy
    }

    private enum SavedKind: String, Decodable {
        case recurring, oneTime, goal, rest
    }

    /// The cadence as saved before `schedule` existed.
    private enum SavedCadence: Decodable {
        case interval(Cadence.Interval)
        case weekdays(Set<Locale.Weekday>)
        case timesPerWeek(Int)
    }

    /// The schedule as saved before one-time tasks had a window and goals and rests were dropped.
    private enum SavedSchedule: Decodable {
        case once(deadline: Date?)
        case goal(SavedGoal)
        case rest
    }

    private struct SavedGoal: Decodable {
        enum Period: String, Decodable {
            case day, week
        }

        var period: Period
    }

    /// How a step was saved when it could run in the background.
    private struct SavedMode: Decodable {
        var mode: String?
    }

    /// Tasks saved before `effort` existed have no such key; they read with the default effort.
    /// A step saved as running in the background reads as a wait after the step before it.
    /// A nap saved before rests were dropped throws `DecodingError.rest`.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let createdAt = try container.decode(Date.self, forKey: .createdAt)
        let (schedule, weekdays) = try Self.schedule(from: decoder, container: container, createdAt: createdAt)
        var requirements = try container.decode(Requirements.self, forKey: .requirements)
        requirements.weekdays.formUnion(weekdays)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            name: try container.decode(String.self, forKey: .name),
            icon: try container.decode(String.self, forKey: .icon),
            schedule: schedule,
            rank: try container.decode(Int.self, forKey: .rank),
            requirements: requirements,
            steps: Self.waits(
                folding: try container.decode([Subtask].self, forKey: .steps),
                runningInTheBackground: try container.decode([SavedMode].self, forKey: .steps).map { $0.mode == "background" }
            ),
            createdAt: createdAt,
            effort: try container.decodeIfPresent(Effort.self, forKey: .effort) ?? Effort()
        )
    }

    /// An older task keeps its meaning: a deadline opens a window from its creation, a goal repeats every day or week,
    /// weekdays become every day on those days, times a week repeat weekly, and an interval keeps its length.
    private static func schedule(
        from decoder: any Decoder,
        container: KeyedDecodingContainer<CodingKeys>,
        createdAt: Date
    ) throws -> (schedule: Schedule, weekdays: Set<Locale.Weekday>) {
        if let schedule = try? container.decode(Schedule.self, forKey: .schedule) {
            return (schedule, [])
        }
        if container.contains(.schedule) {
            return try saved(try container.decode(SavedSchedule.self, forKey: .schedule), createdAt: createdAt)
        }
        let saved = try decoder.container(keyedBy: SavedKeys.self)
        if try saved.decode(SavedKind.self, forKey: .kind) == .rest {
            throw DecodingError.rest
        }
        switch try saved.decodeIfPresent(SavedCadence.self, forKey: .cadence) {
        case .interval(let interval):
            return (.repeating(Cadence(interval: interval)), [])
        case .weekdays(let weekdays):
            return (.repeating(.every(1, .day)), weekdays)
        case .timesPerWeek:
            return (.repeating(.every(1, .week)), [])
        case nil:
            return (.onceBetween(start: createdAt, end: try saved.decodeIfPresent(Date.self, forKey: .mustHappenBy)), [])
        }
    }

    private static func saved(_ schedule: SavedSchedule, createdAt: Date) throws -> (schedule: Schedule, weekdays: Set<Locale.Weekday>) {
        switch schedule {
        case .once(let deadline): (.onceBetween(start: createdAt, end: deadline), [])
        case .goal(let goal): (.repeating(.every(1, goal.period == .day ? .day : .week)), [])
        case .rest: throw DecodingError.rest
        }
    }

    /// Each background step's run and gap added to the gap of the step before it; none first or last.
    private static func waits(folding steps: [Subtask], runningInTheBackground: [Bool]) -> [Subtask] {
        var folded: [Subtask] = []
        for (step, isBackground) in zip(steps, runningInTheBackground) {
            guard isBackground else {
                folded.append(step)
                continue
            }
            if let last = folded.indices.last {
                folded[last].minimumGapToNextStep += step.duration + step.minimumGapToNextStep
            }
        }
        if let last = folded.indices.last {
            folded[last].minimumGapToNextStep = 0
        }
        return folded
    }

    /// The effort of one of its steps: the step's own, or the task's.
    public func effort(of step: Subtask) -> Effort {
        step.effort ?? effort
    }
}
