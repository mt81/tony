import Foundation
import MemberwiseInit

/// The "Task" of the solution document. Named `TonyTask` so that Swift's own `Task` keeps its meaning.
@MemberwiseInit(.public)
public struct TonyTask: Codable, Sendable, Hashable, Identifiable {
    public enum Kind: String, Codable, Sendable, Hashable, CaseIterable {
        case recurring
        case oneTime
        case goal
        /// A nap Tony proposed and the user added: done, it counts as sleep.
        case rest
    }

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
    public var kind: Kind {
        switch schedule {
        case .once: .oneTime
        case .repeating: .recurring
        case .goal: .goal
        case .rest: .rest
        }
    }

    /// Only a one-time task has a deadline.
    public var mustHappenBy: Date? {
        if case .once(let deadline) = schedule { deadline } else { nil }
    }

    public var cadence: Cadence? {
        if case .repeating(let cadence) = schedule { cadence } else { nil }
    }

    /// Only a one-time task can have a deadline.
    public var canHaveDeadline: Bool {
        if case .once = schedule { true } else { false }
    }

    public var hasSeveralSteps: Bool {
        steps.count > 1
    }

    /// A task with a deadline cannot be refused for the day.
    public var canBeRefused: Bool {
        mustHappenBy == nil
    }

    /// Rest tasks are not listed or picked.
    public var isListed: Bool {
        kind != .rest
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

    /// The task as saved from a form: named, with its deadline when it is one-time, unnamed steps named after it,
    /// and no wait after the last step.
    public func finished(name: String, deadline: Date?) -> TonyTask {
        var finished = self
        finished.name = name
        if case .once = schedule {
            finished.schedule = .once(deadline: deadline)
        }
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
    private enum CodingKeys: String, CodingKey {
        case id, name, icon, schedule, rank, requirements, steps, createdAt, effort
    }

    /// The keys of tasks saved before `schedule` existed.
    private enum SavedKeys: String, CodingKey {
        case kind, cadence, mustHappenBy
    }

    /// The cadence as saved before `schedule` existed.
    private enum SavedCadence: Decodable {
        case interval(Cadence.Interval, countedFrom: Cadence.Anchor)
        case weekdays(Set<Locale.Weekday>)
        case timesPerWeek(Int)
    }

    /// How a step was saved when it could run in the background.
    private struct SavedMode: Decodable {
        var mode: String?
    }

    /// Tasks saved before `effort` existed have no such key; they read with the default effort.
    /// A step saved as running in the background reads as a wait after the step before it.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let (schedule, weekdays) = try Self.schedule(from: decoder, container: container)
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
            createdAt: try container.decode(Date.self, forKey: .createdAt),
            effort: try container.decodeIfPresent(Effort.self, forKey: .effort) ?? Effort()
        )
    }

    /// A task saved before `schedule` existed: weekdays become every day on those days, times a week a weekly goal,
    /// and only a one-time task keeps its deadline.
    private static func schedule(
        from decoder: any Decoder,
        container: KeyedDecodingContainer<CodingKeys>
    ) throws -> (schedule: Schedule, weekdays: Set<Locale.Weekday>) {
        if let schedule = try container.decodeIfPresent(Schedule.self, forKey: .schedule) {
            return (schedule, [])
        }
        let saved = try decoder.container(keyedBy: SavedKeys.self)
        if try saved.decode(Kind.self, forKey: .kind) == .rest {
            return (.rest, [])
        }
        switch try saved.decodeIfPresent(SavedCadence.self, forKey: .cadence) {
        case .interval(let interval, let anchor):
            return (.repeating(Cadence(interval: interval, countedFrom: anchor)), [])
        case .weekdays(let weekdays):
            return (.repeating(.every(1, .day)), weekdays)
        case .timesPerWeek(let target):
            return (.goal(Goal(target: target, period: .week)), [])
        case nil:
            return (.once(deadline: try saved.decodeIfPresent(Date.self, forKey: .mustHappenBy)), [])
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
