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

/// Effort as read from a sentence or found in the catalogue: what was not said stays nil.
@MemberwiseInit(.public)
public struct EffortReading: Codable, Sendable, Hashable {
    public var physical: Effort.Physical? = nil
    public var mental: Effort.Mental? = nil
    public var feeling: Effort.Feeling? = nil

    public var isEmpty: Bool {
        physical == nil && mental == nil && feeling == nil
    }

    /// The effort with what was read, and the fallback's value for the rest.
    public func filling(_ fallback: Effort) -> Effort {
        Effort(physical: physical ?? fallback.physical, mental: mental ?? fallback.mental, feeling: feeling ?? fallback.feeling)
    }
}
