import Foundation
import MemberwiseInit

/// What the planner suggests for a day, in time order.
@MemberwiseInit(.public)
public struct DayPlan: Codable, Sendable, Hashable {
    /// Why an item sits where it does. Tony puts this into words; the timeline shows it under the title.
    public enum Reason: String, Codable, Sendable, Hashable, CaseIterable {
        case beforeBlock
        case afterBlock
        case needsEvening
        case earliestFit
    }

    @MemberwiseInit(.public)
    public struct Item: Codable, Sendable, Hashable, Identifiable {
        public var taskID: UUID
        public var stepID: UUID
        /// As long as the step takes at the charge it starts with.
        public var interval: DateInterval
        /// The last moment the step can start for the rest of its task to still fit the day.
        public var latestStart: Date
        public var reason: Reason
        /// The forecast charge when the step starts, in %.
        public var charge: Double? = nil

        public var id: UUID { stepID }
    }

    /// A nap the planner finds better than going on tired, before a step.
    @MemberwiseInit(.public)
    public struct Rest: Codable, Sendable, Hashable, Identifiable {
        public var interval: DateInterval
        public var beforeStepID: UUID

        public var id: UUID { beforeStepID }
    }

    public var items: [Item]
    public var rests: [Rest] = []
    /// Tasks that did not fit today's energy and went to a later day, in the order they were left out.
    public var movedForEnergy: [UUID] = []
    /// Tasks the user took off today, with Not today or a day mode, in that order.
    public var leftToday: [UUID] = []
}

extension DayPlan {
    private enum CodingKeys: String, CodingKey {
        case items, rests, movedForEnergy, leftToday
    }

    /// Plans saved before `rests`, `movedForEnergy` or `leftToday` existed read with none.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            items: try container.decode([Item].self, forKey: .items),
            rests: try container.decodeIfPresent([Rest].self, forKey: .rests) ?? [],
            movedForEnergy: try container.decodeIfPresent([UUID].self, forKey: .movedForEnergy) ?? [],
            leftToday: try container.decodeIfPresent([UUID].self, forKey: .leftToday) ?? []
        )
    }
}

/// Today planned to the minute, and the next days with the tasks the planner gave them.
@MemberwiseInit(.public)
public struct WeekPlan: Codable, Sendable, Hashable {
    @MemberwiseInit(.public)
    public struct Day: Codable, Sendable, Hashable {
        /// The start of the day.
        public var date: Date
        public var plan: DayPlan
    }

    /// Today first, then the days after it.
    public var days: [Day]
}

/// What the user can answer to a suggested item.
public enum PlanAction: String, Codable, Sendable, Hashable, CaseIterable {
    case done
    case later
    case notToday
}
