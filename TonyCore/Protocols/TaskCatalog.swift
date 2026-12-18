import Foundation

/// The shared catalogue of how common tasks break down into steps (D14). Every device gets the same answer for the same task.
public protocol TaskCatalog: Sendable {
    /// How a task with this name is done, its steps named in the locale's language, or nil when the catalogue does not know the task.
    func template(forTaskNamed name: String, locale: Locale) async throws -> TaskTemplate?
}

public struct TaskTemplate: Codable, Sendable, Hashable {
    public var steps: [StepTemplate]
    /// Nil when the catalogue does not say how hard the task is.
    public var effort: Effort? = nil

    public init(steps: [StepTemplate], effort: Effort? = nil) {
        self.steps = steps
        self.effort = effort
    }
}

public struct StepTemplate: Codable, Sendable, Hashable {
    public var name: String
    public var duration: TimeInterval
    public var minimumGapToNextStep: TimeInterval = 0
    /// Nil when the step is as hard as its task.
    public var effort: Effort? = nil

    public init(name: String, duration: TimeInterval, minimumGapToNextStep: TimeInterval = 0, effort: Effort? = nil) {
        self.name = name
        self.duration = duration
        self.minimumGapToNextStep = minimumGapToNextStep
        self.effort = effort
    }

    public func step(id: UUID) -> Subtask {
        Subtask(id: id, name: name, duration: duration, minimumGapToNextStep: minimumGapToNextStep, effort: effort)
    }
}
