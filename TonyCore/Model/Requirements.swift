import Foundation

/// Where and when something fits. The empty value means anywhere, any time, any weather.
public struct Requirements: Codable, Sendable, Hashable {
    public var location: Location? = nil
    public var windows: Set<Window> = []
    /// The days it can happen on; empty for any day.
    public var weekdays: Set<Locale.Weekday> = []
    /// The weather it can happen in; empty for any weather.
    public var neededWeather: Set<WeatherCondition> = []

    public init(
        location: Location? = nil,
        windows: Set<Window> = [],
        weekdays: Set<Locale.Weekday> = [],
        neededWeather: Set<WeatherCondition> = []
    ) {
        self.location = location
        self.windows = windows
        self.weekdays = weekdays
        self.neededWeather = neededWeather
    }
}

extension Requirements {
    public static let workweek: Set<Locale.Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]
    static let allWeekdays: Set<Locale.Weekday> = workweek.union([.saturday, .sunday])

    /// The days it allows, seven when it has no limit.
    public var allowedDayCount: Int {
        weekdays.isEmpty ? 7 : weekdays.count
    }

    /// Whether the day the date falls on is one it allows.
    func allows(_ date: Date, calendar: Calendar) -> Bool {
        weekdays.isEmpty || weekdays.contains(calendar.localeWeekday(of: date))
    }

    /// Turning off the last day turns all on; all seven on is no limit.
    public mutating func setWeekday(_ day: Locale.Weekday, isOn: Bool) {
        var days = weekdays.isEmpty ? Self.allWeekdays : weekdays
        if isOn {
            days.insert(day)
        } else {
            days.remove(day)
        }
        weekdays = days.count == 7 ? [] : days
    }
}

extension Requirements {
    private enum CodingKeys: String, CodingKey {
        case location, windows, weekdays, neededWeather
    }

    /// Tasks saved before `neededWeather` or `weekdays` existed have no such key; they read as any weather and any day.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            location: try container.decodeIfPresent(Location.self, forKey: .location),
            windows: try container.decode(Set<Window>.self, forKey: .windows),
            weekdays: try container.decodeIfPresent(Set<Locale.Weekday>.self, forKey: .weekdays) ?? [],
            neededWeather: try container.decodeIfPresent(Set<WeatherCondition>.self, forKey: .neededWeather) ?? []
        )
    }
}
