import Observation
import Synchronization

@Observable
public final class RecordingDestination: LogDestination {
    public let levels: Set<Level>
    private let capacity: Int
    @ObservationIgnored private let storage = Mutex<[Entry]>([])

    public init(levels: Set<Level>, capacity: Int) {
        self.levels = levels
        self.capacity = capacity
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
}
