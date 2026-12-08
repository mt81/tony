import Foundation
import Yams

/// Every tunable value of the scheduler, read from `SchedulerConfiguration.yaml` so it can be changed without touching code.
public struct SchedulerConfiguration: Codable, Sendable, Hashable {
    var rankWeight: Double
    var neglectWeight: Double
    /// Neglect grows exponentially, so it is capped before it is weighed.
    var maximumNeglect: Double
    /// Starting guess: the cap of days a new set is searched, from today.
    var searchDays: Int

    public var energy: EnergyConfiguration

    /// The values shipped with the app.
    public static func bundled() throws -> SchedulerConfiguration {
        guard let url = #bundle.url(forResource: "SchedulerConfiguration", withExtension: "yaml") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try YAMLDecoder().decode(SchedulerConfiguration.self, from: String(contentsOf: url, encoding: .utf8))
    }
}
