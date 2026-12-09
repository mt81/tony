import Foundation

/// Why the scheduler refuses what the user asked for.
public enum SchedulerRefusal: Error, Equatable, Sendable {
    /// A later step of the task's set is done, so an earlier one cannot be taken back.
    case laterStepDone
}
