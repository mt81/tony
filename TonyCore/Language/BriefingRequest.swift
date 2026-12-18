import Foundation

/// Everything needed to word one day's briefing and to check the wording: the plan as text, already in the user's language,
/// and the facts a briefing may name.
public struct BriefingRequest: Sendable, Hashable {
    public struct Item: Sendable, Hashable {
        public var time: String
        public var title: String

        public init(time: String, title: String) {
            self.time = time
            self.title = title
        }
    }

    public var instructions: String
    /// Lines before the tasks: the day, the person's name.
    public var header: [String]
    public var items: [Item]
    /// Lines after the tasks: the busy blocks or that nothing is planned, the overdue tasks, the energy changes.
    public var footer: [String]
    /// The times of day a briefing may name, in minutes after midnight: task starts and the edges of busy blocks.
    public var allowedMinutes: Set<Int>
    /// The user's tasks that are not planned today. A briefing must not name them.
    public var otherTaskNames: [String]

    public init(
        instructions: String,
        header: [String],
        items: [Item],
        footer: [String],
        allowedMinutes: Set<Int>,
        otherTaskNames: [String]
    ) {
        self.instructions = instructions
        self.header = header
        self.items = items
        self.footer = footer
        self.allowedMinutes = allowedMinutes
        self.otherTaskNames = otherTaskNames
    }

    /// The prompt stays well under the model's context window: about four characters make a token.
    public static let characterBudget = 1200

    public func prompt() -> String {
        prompt(characterBudget: Self.characterBudget)
    }

    /// The plan as compact text. Over the budget, the last tasks go.
    public func prompt(characterBudget: Int) -> String {
        func text(_ items: [Item]) -> String {
            (header + items.map { "\($0.time) \($0.title)" } + footer).joined(separator: "\n")
        }
        var kept = items
        while !kept.isEmpty, text(kept).count > characterBudget {
            kept.removeLast()
        }
        return text(kept)
    }
}

extension BriefingRequest: WordingRequest {
    public func shown(_ answer: String) -> String? {
        BriefingValidator.problems(in: answer, for: self).isEmpty ? answer.trimmingCharacters(in: .whitespacesAndNewlines) : nil
    }
}
