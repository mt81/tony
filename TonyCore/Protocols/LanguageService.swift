import Foundation

/// The on-device language model. It only words what the scheduler decided and reads what the user typed; it never decides the plan.
/// The app provides the real adapter; tests use fakes.
public protocol LanguageService: Sendable {
    /// Words what the prompt describes, following the instructions. Throws when the model cannot answer.
    func wording(instructions: String, prompt: String) async throws -> String
    /// Reads one sentence as a task: its name, icon, how it repeats, when it fits, its sub tasks and deadline.
    /// Throws when the model cannot answer.
    func taskReading(instructions: String, sentence: String) async throws -> TaskReading
    /// Reads a description of the user's week as a routine. Throws when the model cannot answer.
    func routine(instructions: String, description: String) async throws -> Routine
}
