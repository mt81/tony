import Observation
import Synchronization

@Observable
public final class RecordingDestination: LogDestination {
    public let levels: Set<Level>
    private let capacity: Int
    @ObservationIgnored private let storage: Mutex<[Entry]>

    public init(levels: Set<Level>, capacity: Int, entries: [Entry] = []) {
        self.levels = levels
        self.capacity = capacity
        storage = Mutex(Array(entries.suffix(capacity)))
    }

    public var entries: [Entry] {
        access(keyPath: \.entries)
        return storage.withLock { $0 }
    }

    public func receive(_ entry: Entry) {
        withMutation(keyPath: \.entries) {
            storage.withLock { entries in
                entries.append(entry)
                entries.removeFirst(max(0, entries.count - capacity))
            }
        }
    }

    public func clear() {
        withMutation(keyPath: \.entries) {
            storage.withLock { $0.removeAll() }
        }
    }
}
