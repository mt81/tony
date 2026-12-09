import Foundation
import Testing
@testable import TonyCore

private let now = Fixtures.date(november: 10).addingTimeInterval(10 * 3600)

private func at(_ hour: Int, _ minute: Int = 0) -> Date {
    Fixtures.date(november: 10).addingTimeInterval(TimeInterval(hour * 3600 + minute * 60))
}

private func entry(_ title: String, start: Date, doneAt: Date? = nil) -> HeaderRequest.Entry {
    HeaderRequest.Entry(title: title, start: start, completedAt: doneAt)
}

private func header(_ entries: [HeaderRequest.Entry], now: Date = now) -> HeaderRequest {
    HeaderRequest.today(instructions: "Word it.", entries: entries, now: now, calendar: Fixtures.calendar)
}

private func request(task: String? = "Workout", titles: [String] = ["Workout", "Clean the stairs"]) -> HeaderRequest {
    HeaderRequest(instructions: "Word it.", state: .completed, load: .normal, task: task, titlesToday: titles)
}

// MARK: State

struct StateCase: Sendable, CustomTestStringConvertible {
    var testDescription: String
    var now: Date
    var entries: [HeaderRequest.Entry]
    var state: HeaderState
}

@Test(arguments: [
    StateCase(
        testDescription: "all three tasks done",
        now: at(12),
        entries: [entry("Plants", start: at(8), doneAt: at(8, 30)), entry("Workout", start: at(9), doneAt: at(9, 40)), entry("Vacuum", start: at(10), doneAt: at(10, 30))],
        state: .allDone
    ),
    StateCase(
        testDescription: "Workout done 20 minutes ago, two tasks left",
        now: at(10),
        entries: [entry("Workout", start: at(9), doneAt: at(9, 40)), entry("Plants", start: at(14)), entry("Vacuum", start: at(16))],
        state: .completed
    ),
    StateCase(
        testDescription: "at 10:00 a 9:00 task is not done",
        now: at(10),
        entries: [entry("Plants", start: at(9)), entry("Vacuum", start: at(15))],
        state: .slipping
    ),
    StateCase(
        testDescription: "at 8:00 three tasks before noon",
        now: at(8),
        entries: [entry("Plants", start: at(9)), entry("Workout", start: at(10)), entry("Vacuum", start: at(11))],
        state: .busyMorning
    ),
    StateCase(testDescription: "at 8:00 one task at 15:00", now: at(8), entries: [entry("Plants", start: at(15))], state: .dayStart)
])
func theStateIsTheFirstRuleTheDayMeets(_ stateCase: StateCase) {
    // Notion row 2
    #expect(header(stateCase.entries, now: stateCase.now).state == stateCase.state)
}

@Test func aTaskPassedWithoutBeingDoneBeatsOneDoneLongAgo() {
    // Notion row 3
    let entries = [entry("Workout", start: at(7), doneAt: at(8)), entry("Plants", start: at(9))]

    #expect(header(entries, now: at(10)).state == .slipping)
}

// MARK: Load and task

@Test(arguments: [(0, HeaderLoad.light), (2, .light), (3, .normal), (5, .normal), (6, .full), (9, .full)])
func theLoadCountsTheTasksStillToDo(count: Int, load: HeaderLoad) {
    // Notion row 4
    let entries = (0..<count).map { entry("Task \($0)", start: at(15 + $0 % 3)) }

    #expect(header(entries, now: at(8)).load == load)
}

@Test func theTaskIsTheLastOneDoneToday() {
    // Notion row 5
    let done = [entry("Workout", start: at(7), doneAt: at(7, 36)), entry("Plants", start: at(8), doneAt: at(8, 10))]

    #expect(header(done, now: at(9)).task == "Plants")
    #expect(header([entry("Plants", start: at(15))], now: at(9)).task == nil)
}

// MARK: Prompt

@Test func thePromptIsThreeLines() {
    // Notion row 6
    #expect(request().prompt() == "STATE: completed\nLOAD: normal\nTASK: Workout")
}

// MARK: Check of the answer

@Test func aCleanAnswerIsShownAsIs() {
    // Notion row 7
    #expect(request().line(from: "Workout done. Hardest one is out of the way.") == "Workout done. Hardest one is out of the way.")
}

@Test func anAnswerIsCutToItsFirstTwelveWords() {
    // Notion row 8
    let answer = "One two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen"

    #expect(request().line(from: answer) == "One two three four five six seven eight nine ten eleven twelve")
}

@Test(arguments: [
    "should", "must", "still haven't", "behind", "overdue", "streak",
    "doit", "dois", "devrais", "il faut", "toujours pas", "en retard", "série"
])
func anAnswerWithABannedWordOrPhraseIsRejected(banned: String) {
    // Notion row 9
    #expect(request().line(from: "Today you \(banned) go on.") == nil)
    #expect(request().line(from: "Today you \(banned.uppercased()) go on.") == nil)
    #expect(request().line(from: "\(banned.capitalized) go on.") == nil)
}

@Test func aBannedWordIsRejectedWhateverTheAccents() {
    // Notion row 9
    #expect(request().line(from: "Une Serie de pas.") == nil)
    #expect(request().line(from: "Une SÉRIE de pas.") == nil)
}

@Test func aBannedWordInsideAnotherWordIsAccepted() {
    // Notion row 9
    #expect(request().line(from: "Mustard is in the fridge.") == "Mustard is in the fridge.")
}

@Test func anAnswerNamingAnotherTaskOfTodayIsRejected() {
    // Notion row 10
    #expect(request().line(from: "Clean the stairs is next.") == nil)
}
