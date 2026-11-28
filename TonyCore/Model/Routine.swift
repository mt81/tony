import Foundation
import MemberwiseInit

/// The usual week. Times of day are hour and minute components, resolved against a calendar when a day is built.
@MemberwiseInit(.public)
public struct Routine: Codable, Sendable, Hashable {
    public var homeDays: Set<Locale.Weekday>
    public var officeDays: Set<Locale.Weekday>
    public var workStart: DateComponents
    public var workEnd: DateComponents
    public var wakeTime: DateComponents
    public var bedtime: DateComponents
    /// The lunch break inside the workday; a calendar event for lunch overrides it.
    public var lunchStart: DateComponents = Routine.standardLunchStart
    public var lunchEnd: DateComponents = Routine.standardLunchEnd
    /// Where the weather is read; nil until the user saves one.
    public var place: Place? = nil

    public static let standardLunchStart = DateComponents(hour: 12, minute: 30)
    public static let standardLunchEnd = DateComponents(hour: 13, minute: 30)
}

extension Routine {
    private enum CodingKeys: String, CodingKey {
        case homeDays, officeDays, workStart, workEnd, wakeTime, bedtime, lunchStart, lunchEnd, place
    }

    /// Routines saved before the lunch break existed have none; they read with the standard one.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            homeDays: try container.decode(Set<Locale.Weekday>.self, forKey: .homeDays),
            officeDays: try container.decode(Set<Locale.Weekday>.self, forKey: .officeDays),
            workStart: try container.decode(DateComponents.self, forKey: .workStart),
            workEnd: try container.decode(DateComponents.self, forKey: .workEnd),
            wakeTime: try container.decode(DateComponents.self, forKey: .wakeTime),
            bedtime: try container.decode(DateComponents.self, forKey: .bedtime),
            lunchStart: try container.decodeIfPresent(DateComponents.self, forKey: .lunchStart) ?? Routine.standardLunchStart,
            lunchEnd: try container.decodeIfPresent(DateComponents.self, forKey: .lunchEnd) ?? Routine.standardLunchEnd,
            place: try container.decodeIfPresent(Place.self, forKey: .place)
        )
    }
}
