import Foundation
import MemberwiseInit

/// Where and when something fits. The empty value means anywhere, any time, any weather.
@MemberwiseInit(.public)
public struct Requirements: Codable, Sendable, Hashable {
    public var location: Location? = nil
    public var windows: Set<Window> = []
    /// The days it can happen on; empty for any day.
    public var weekdays: Set<Locale.Weekday> = []
    /// The weather it can happen in; empty for any weather.
    public var neededWeather: Set<WeatherCondition> = []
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
