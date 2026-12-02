#if DEBUG
import Foundation
import Testing
import TonyCore
@testable import TonyPresentation

private func entry(_ number: Int, trigger: RefreshTrigger = .appRefresh) -> RefreshLog.Entry {
    RefreshLog.Entry(date: Date(timeIntervalSince1970: Double(number) * 3_600), trigger: trigger, duration: 1.5)
}

@Test func theLogKeepsTheNewestEntryFirst() {
    let log = RefreshLog().appending(entry(1)).appending(entry(2, trigger: .health)).appending(entry(3))

    #expect(log.entries == [entry(3), entry(2, trigger: .health), entry(1)])
}

@Test func theLogKeepsAtMostTwoHundredEntriesAndDropsTheOldest() {
    let log = (1...205).reduce(RefreshLog()) { $0.appending(entry($1)) }

    #expect(log.entries.count == 200)
    #expect(log.entries.first == entry(205))
    #expect(log.entries.last == entry(6))
}
#endif
