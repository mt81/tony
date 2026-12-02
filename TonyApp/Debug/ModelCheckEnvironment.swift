#if DEBUG
import Foundation
import TonyPresentation
import UIKit

/// Debug builds only: what the model check screen needs from the system.
enum ModelCheckEnvironment {
    static var live: ModelCheckFeature.Environment {
        ModelCheckFeature.Environment(
            languageService: FoundationModelsLanguageService(),
            availability: { ModelExtensionCheck.availability },
            system: {
                let version = ProcessInfo.processInfo.operatingSystemVersionString
                return await "\(UIDevice.current.systemName) \(version) · \(UIDevice.current.model)"
            },
            extensionChecks: { ModelExtensionCheck.lastResults() }
        )
    }
}
#endif
