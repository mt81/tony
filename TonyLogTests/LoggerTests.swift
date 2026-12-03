import Foundation
import Testing
@testable import TonyLog

private let plan = Subject(rawValue: "plan")
private let weather = Subject(rawValue: "weather")

@Test func aDestinationGetsOnlyItsSubjectsAndLevels() {
    let logger = Logger()
    let recording = RecordingDestination(levels: [.info, .error], capacity: 10)
    let subscription = logger.subscribe(recording, to: [plan])

    logger.log(.info, [plan], "kept")
    logger.log(.debug, [plan], "below its levels")
    logger.log(.error, [weather], "another subject")
    logger.log(.error, [weather, plan], "one of its subjects")

    #expect(recording.entries.map(\.message) == ["kept", "one of its subjects"])
    withExtendedLifetime(subscription) {}
}

@Test func aCancelledSubscriptionGetsNothingMore() {
    let logger = Logger()
    let recording = RecordingDestination(levels: [.info], capacity: 10)
    var subscription: Subscription? = logger.subscribe(recording, to: [plan])

    logger.log(.info, [plan], "before")
    subscription = nil
    logger.log(.info, [plan], "after")

    #expect(recording.entries.map(\.message) == ["before"])
    #expect(subscription == nil)
}

@Test func theRecordingKeepsOnlyTheNewestEntries() {
    let logger = Logger()
    let recording = RecordingDestination(levels: [.debug], capacity: 2)
    let subscription = logger.subscribe(recording, to: [plan])

    for number in 1...3 {
        logger.log(.debug, [plan], "\(number)")
    }

    #expect(recording.entries.map(\.message) == ["2", "3"])
    withExtendedLifetime(subscription) {}
}

@Test func theFileKeepsTheNewestEntriesAcrossLaunches() throws {
    let url = URL.temporaryDirectory.appending(path: "\(UUID()).log")
    defer { try? FileManager.default.removeItem(at: url) }
    let logger = Logger()
    let subscription = logger.subscribe(FileDestination(url: url, levels: [.debug], capacity: 2), to: [plan])

    for number in 1...3 {
        logger.log(.debug, [plan], "\(number)")
    }

    #expect(FileDestination(url: url, levels: [.debug], capacity: 2).entries().map(\.message) == ["2", "3"])
    withExtendedLifetime(subscription) {}
}
