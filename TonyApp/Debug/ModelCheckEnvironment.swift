#if DEBUG
import Foundation
import TonyAdapters
import TonyLog
import TonyPresentation
import UIKit

/// Debug builds only: what the model check screen needs from the system.
enum ModelCheckEnvironment {
    static var live: ModelCheckFeature.Environment {
        ModelCheckFeature.Environment(
            languageService: FoundationModelsLanguageService(),
            availability: { ModelProbe.availability },
            system: {
                let version = ProcessInfo.processInfo.operatingSystemVersionString
                return await "\(UIDevice.current.systemName) \(version) · \(UIDevice.current.model)"
            },
            extensionChecks: { widgetChecks() }
        )
    }
    private static func widgetChecks() -> [String] {
        let messages = SharedLog.url
            .map { FileDestination(url: $0, levels: [.info], capacity: 2000).entries() }?
            .filter { $0.subjects.contains(.model) }
            .map(\.message) ?? []
        return messages.isEmpty ? ["Widget: has not run yet"] : messages
    }
}
#endif
