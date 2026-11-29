import MemberwiseInit

/// Every feature flag, in one place, with local values for now.
@MemberwiseInit(.public)
public struct FeatureFlags: Sendable, Equatable {
    /// Each timeline item shows its forecast charge next to its time. Never shown to users.
    public var showsCharge: Bool

    /// The values of this build: the charge in Debug builds only.
    public static var local: FeatureFlags {
        #if DEBUG
        FeatureFlags(showsCharge: true)
        #else
        FeatureFlags(showsCharge: false)
        #endif
    }
}
