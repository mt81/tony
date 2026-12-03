import Foundation
import Synchronization

public final class FileDestination: LogDestination {
    public let levels: Set<Level>
    private let url: URL
    private let capacity: Int
    /// The file's line count, read once, so that a write does not read the whole file to know when to trim.
    private let lineCount = Mutex<Int?>(nil)

    public init(url: URL, levels: Set<Level>, capacity: Int) {
        self.url = url
        self.levels = levels
        self.capacity = capacity
    }

    public func entries() -> [Entry] {
        lineCount.withLock { _ in newest() }
    }

    public func receive(_ entry: Entry) {
        lineCount.withLock { count in
            guard let line = try? JSONEncoder().encode(entry) else { return }
            append(line + Data("\n".utf8))
            let written = (count ?? lines().count - 1) + 1
            count = written > 2 * capacity ? trim() : written
        }
    }

    private func lines() -> [Data] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return data.split(separator: UInt8(ascii: "\n")).map(Data.init)
    }

    private func newest() -> [Entry] {
        let decoder = JSONDecoder()
        let entries = lines().compactMap { try? decoder.decode(Entry.self, from: $0) }
        return Array(entries.suffix(capacity))
    }

    private func append(_ data: Data) {
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: url)
        }
    }

    private func trim() -> Int {
        let encoder = JSONEncoder()
        let kept = newest().compactMap { try? encoder.encode($0) + Data("\n".utf8) }
        try? Data(kept.joined()).write(to: url, options: .atomic)
        return kept.count
    }
}
