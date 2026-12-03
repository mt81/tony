public protocol LogDestination: Sendable {
    var levels: Set<Level> { get }
    func receive(_ entry: Entry)
}
