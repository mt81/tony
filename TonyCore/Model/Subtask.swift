import Foundation

/// One part of a multi-step task. Steps run in the order of `TonyTask.steps`; a wait between two of them, while something
/// runs on its own, is the gap to the next step.
public struct Subtask: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var name: String
    public var duration: TimeInterval
    /// The wait before the next step; nothing on the last.
    public var minimumGapToNextStep: TimeInterval = 0
    public var requirements: Requirements = Requirements()
    /// Nil when the step is as hard as its task.
    public var effort: Effort? = nil

    public init(
        id: UUID,
        name: String,
        duration: TimeInterval,
        minimumGapToNextStep: TimeInterval = 0,
        requirements: Requirements = Requirements(),
        effort: Effort? = nil
    ) {
        self.id = id
        self.name = name
        self.duration = duration
        self.minimumGapToNextStep = minimumGapToNextStep
        self.requirements = requirements
        self.effort = effort
    }
}

extension Subtask {
    /// A step with no name yet, as long as new steps start.
    public static func blank(id: UUID) -> Subtask {
        Subtask(id: id, name: "", duration: 30 * 60)
    }
}
