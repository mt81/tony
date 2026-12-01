import Foundation
import MemberwiseInit

/// The shared catalogue of how common tasks break down into steps (D14). Every device gets the same answer for the same task.
public protocol TaskCatalog: Sendable {
    /// How a task with this name is done, its steps named in the locale's language, or nil when the catalogue does not know the task.
    func template(forTaskNamed name: String, locale: Locale) async throws -> TaskTemplate?
}

@MemberwiseInit(.public)
public struct TaskTemplate: Codable, Sendable, Hashable {
    public var steps: [StepTemplate]
    /// Nil when the catalogue does not say how hard the task is.
    public var effort: Effort? = nil
}

@MemberwiseInit(.public)
public struct StepTemplate: Codable, Sendable, Hashable {
    public var name: String
    public var mode: Step.Mode = .active
    public var duration: TimeInterval
    public var minimumGapToNextStep: TimeInterval = 0
    /// Nil when the step is as hard as its task.
    public var effort: Effort? = nil

    public func step(id: UUID) -> Step {
        Step(id: id, name: name, mode: mode, duration: duration, minimumGapToNextStep: minimumGapToNextStep, effort: effort)
    }
}
