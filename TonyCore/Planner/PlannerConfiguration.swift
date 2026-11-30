import Foundation
import Yams

/// Every tunable value of the planner, read from `PlannerConfiguration.yaml` so it can be changed without touching code.
public struct PlannerConfiguration: Codable, Sendable, Hashable {
    public var rankWeight: Double
    public var neglectWeight: Double
    public var goalPressureWeight: Double
    /// Neglect grows exponentially, so it is capped before it is weighed.
    public var maximumNeglect: Double

    public var energy: EnergyConfiguration

    /// The values shipped with the app.
    public static func bundled() throws -> PlannerConfiguration {
        guard let url = #bundle.url(forResource: "PlannerConfiguration", withExtension: "yaml") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try YAMLDecoder().decode(PlannerConfiguration.self, from: String(contentsOf: url, encoding: .utf8))
    }
}
