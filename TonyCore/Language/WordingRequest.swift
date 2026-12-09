import Foundation

/// What the language service is asked to word, and the check of its answer. The model words; the request decides what may be shown.
public protocol WordingRequest: Sendable, Hashable {
    var instructions: String { get }
    func prompt() -> String
    /// The text to show for the model's answer; nil when the answer is rejected.
    func shown(_ answer: String) -> String?
}
