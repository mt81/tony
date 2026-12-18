import Foundation

/// The "Task" of the solution document. Named `TonyTask` so that Swift's own `Task` keeps its meaning.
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

    public init(
        id: UUID,
        name: String,
        icon: String,
        schedule: Schedule,
        rank: Int,
        requirements: Requirements = Requirements(),
        steps: [Subtask] = [],
        createdAt: Date,
        effort: Effort = Effort()
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.schedule = schedule
        self.rank = rank
        self.requirements = requirements
        self.steps = steps
        self.createdAt = createdAt
        self.effort = effort
    }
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
    /// The effort of one of its steps: the step's own, or the task's.
    public func effort(of step: Subtask) -> Effort {
        step.effort ?? effort
    }
}
