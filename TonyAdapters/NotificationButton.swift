public struct NotificationButton: Sendable, Equatable {
    public var identifier: String
    public var title: String
    public var isDestructive: Bool

    public init(identifier: String, title: String, isDestructive: Bool = false) {
        self.identifier = identifier
        self.title = title
        self.isDestructive = isDestructive
    }
}
