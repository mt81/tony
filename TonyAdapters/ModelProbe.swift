import Foundation
import FoundationModels
import TonyLog

extension Subject {
    public static let model = Subject(rawValue: "model")
}

/// Tries the on-device model from where it runs, and logs what happened.
public enum ModelProbe {
    public static var availability: String {
        switch SystemLanguageModel.default.availability {
        case .available: "available"
        case .unavailable(.deviceNotEligible): "unavailable, this device cannot run it"
        case .unavailable(.appleIntelligenceNotEnabled): "unavailable, Apple Intelligence is off"
        case .unavailable(.modelNotReady): "unavailable, the model is not ready (still downloading?)"
        case .unavailable: "unavailable"
        }
    }

    public static func run(from origin: String) async {
        let start = ContinuousClock.now
        let outcome: String
        do {
            let response = try await LanguageModelSession().respond(to: "Answer with one word: ready")
            let seconds = (ContinuousClock.now - start).formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 2)))
            outcome = "answered \"\(response.content.prefix(40))\" in \(seconds)"
        } catch {
            outcome = "no answer: \(error.localizedDescription)"
        }
        Logger.shared.log(.info, [.model], "\(origin) model \(availability), \(outcome)")
    }
}
