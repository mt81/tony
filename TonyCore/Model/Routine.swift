import Foundation

/// The usual week. Times of day are hour and minute components, resolved against a calendar when a day is built.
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

    public init(
        homeDays: Set<Locale.Weekday>,
        officeDays: Set<Locale.Weekday>,
        workStart: DateComponents,
        workEnd: DateComponents,
        wakeTime: DateComponents,
        bedtime: DateComponents,
        lunchStart: DateComponents = Routine.standardLunchStart,
        lunchEnd: DateComponents = Routine.standardLunchEnd,
        place: Place? = nil
    ) {
        self.homeDays = homeDays
        self.officeDays = officeDays
        self.workStart = workStart
        self.workEnd = workEnd
        self.wakeTime = wakeTime
        self.bedtime = bedtime
        self.lunchStart = lunchStart
        self.lunchEnd = lunchEnd
        self.place = place
    }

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

extension Routine {
    /// Where the user spends a weekday.
    public enum DayType: String, Sendable, CaseIterable {
        case home
        case office
        case off
    }

    public func dayType(of weekday: Locale.Weekday) -> DayType {
        if officeDays.contains(weekday) { .office } else if homeDays.contains(weekday) { .home } else { .off }
    }

    public mutating func setDayType(_ type: DayType, for weekday: Locale.Weekday) {
        homeDays.remove(weekday)
        officeDays.remove(weekday)
        switch type {
        case .home: homeDays.insert(weekday)
        case .office: officeDays.insert(weekday)
        case .off: break
        }
    }

    /// Work has to end after it starts, or the day has no work hours to plan around.
    public var hasValidWorkHours: Bool {
        workStart.minutesIntoDay < workEnd.minutesIntoDay
    }

    public var hasValidLunch: Bool {
        lunchStart.minutesIntoDay < lunchEnd.minutesIntoDay
    }

    public var isValid: Bool {
        hasValidWorkHours && hasValidLunch
    }

    /// A routine read from the user's words keeps the place and lunch of the one it replaces: the words do not carry them.
    public func keepingPlaceAndLunch(of previous: Routine) -> Routine {
        var kept = self
        kept.place = previous.place
        kept.lunchStart = previous.lunchStart
        kept.lunchEnd = previous.lunchEnd
        return kept
    }
}

extension DateComponents {
    fileprivate var minutesIntoDay: Int {
        (hour ?? 0) * 60 + (minute ?? 0)
    }
}

extension Routine {
    /// Used until the user has entered their own: up at 7:00, work at home 9:00 to 17:00 on weekdays, bed at 23:00.
    public static let standard = Routine(
        homeDays: [.monday, .tuesday, .wednesday, .thursday, .friday],
        officeDays: [],
        workStart: DateComponents(hour: 9, minute: 0),
        workEnd: DateComponents(hour: 17, minute: 0),
        wakeTime: DateComponents(hour: 7, minute: 0),
        bedtime: DateComponents(hour: 23, minute: 0)
    )
}
