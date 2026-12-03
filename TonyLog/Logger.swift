import Foundation
import Synchronization

public final class Subscription: Sendable {
    private let unsubscribe: @Sendable () -> Void

    fileprivate init(unsubscribe: @escaping @Sendable () -> Void) {
        self.unsubscribe = unsubscribe
    }

    deinit {
        unsubscribe()
    }
}

public final class Logger: Sendable {
    public static let shared = Logger()

    private struct Registration {
        let destination: any LogDestination
        let subjects: Set<Subject>
    }

    private let now: @Sendable () -> Date
    private let registrations = Mutex<[UUID: Registration]>([:])

    public init(now: @escaping @Sendable () -> Date = Date.init) {
        self.now = now
    }

    public func log(_ level: Level, _ subjects: Set<Subject>, _ message: @autoclosure () -> String) {
        // Delivered outside the lock, so a destination may log in turn.
        let receivers = registrations.withLock { registrations in
            registrations.values.filter { $0.destination.levels.contains(level) && !$0.subjects.isDisjoint(with: subjects) }
        }
        guard !receivers.isEmpty else { return }
        let entry = Entry(date: now(), level: level, subjects: subjects, message: message())
        for receiver in receivers {
            receiver.destination.receive(entry)
        }
    }

    public func subscribe(_ destination: any LogDestination, to subjects: Set<Subject>) -> Subscription {
        let identifier = UUID()
        registrations.withLock { $0[identifier] = Registration(destination: destination, subjects: subjects) }
        return Subscription { [weak self] in
            self?.registrations.withLock { $0[identifier] = nil }
        }
    }
}
