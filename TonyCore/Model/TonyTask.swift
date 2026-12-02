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
    public var kind: Kind
    public var rank: Int
    public var cadence: Cadence? = nil
    public var requirements: Requirements = Requirements()
    public var steps: [Step] = []
    public var mustHappenBy: Date? = nil
    public var createdAt: Date
    /// How hard the task is; a step's own effort wins over it.
    public var effort: Effort = Effort()
}

extension TonyTask {
    private enum CodingKeys: String, CodingKey {
        case id, name, icon, kind, rank, cadence, requirements, steps, mustHappenBy, createdAt, effort
    }

    /// How a step was saved when it could run in the background.
    private struct SavedMode: Decodable {
        var mode: String?
    }

    /// Tasks saved before `effort` existed have no such key; they read with the default effort.
    /// A step saved as running in the background reads as a wait after the step before it.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            name: try container.decode(String.self, forKey: .name),
            icon: try container.decode(String.self, forKey: .icon),
            kind: try container.decode(Kind.self, forKey: .kind),
            rank: try container.decode(Int.self, forKey: .rank),
            cadence: try container.decodeIfPresent(Cadence.self, forKey: .cadence),
            requirements: try container.decode(Requirements.self, forKey: .requirements),
            steps: Self.waits(
                folding: try container.decode([Step].self, forKey: .steps),
                runningInTheBackground: try container.decode([SavedMode].self, forKey: .steps).map { $0.mode == "background" }
            ),
            mustHappenBy: try container.decodeIfPresent(Date.self, forKey: .mustHappenBy),
            createdAt: try container.decode(Date.self, forKey: .createdAt),
            effort: try container.decodeIfPresent(Effort.self, forKey: .effort) ?? Effort()
        )
    }

    /// Each background step's run and gap added to the gap of the step before it; none first or last.
    private static func waits(folding steps: [Step], runningInTheBackground: [Bool]) -> [Step] {
        var folded: [Step] = []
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
    public func effort(of step: Step) -> Effort {
        step.effort ?? effort
    }
}
