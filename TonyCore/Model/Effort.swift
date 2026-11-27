import MemberwiseInit

/// How hard something is: on the body, on the mind, and how it feels to do.
@MemberwiseInit(.public)
public struct Effort: Codable, Sendable, Hashable {
    public enum Physical: String, Codable, Sendable, Hashable, CaseIterable {
        case none
        case light
        case moderate
        case hard
    }

    public enum Mental: String, Codable, Sendable, Hashable, CaseIterable {
        case none
        case light
        case focused
        case demanding
    }

    public enum Feeling: String, Codable, Sendable, Hashable, CaseIterable {
        case neutral
        case tedious
        case stressful
        case enjoyable
    }

    public var physical: Physical = .light
    public var mental: Mental = .light
    public var feeling: Feeling = .neutral
}
