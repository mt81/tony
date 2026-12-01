import Foundation
import TonyCore

/// Health's sleep, workouts, heart rate and steps.
struct HealthKitSource: HealthSource {
    func samples(in interval: DateInterval) async throws -> HealthSamples {
        HealthSamples()
    }
}
