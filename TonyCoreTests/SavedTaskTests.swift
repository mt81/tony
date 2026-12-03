import Foundation
import Testing
@testable import TonyCore

/// A task as the app saved it before schedules: with a `kind`, a `cadence` and a `mustHappenBy`.
struct SavedTaskCase: Sendable, CustomTestStringConvertible {
    var testDescription: String
    var kind: String
    /// The saved cadence, as the JSON the app wrote; nil when the task had none.
    var cadence: String?
    /// Seconds since the reference date; nil when the task had no deadline.
    var mustHappenBy: Int?
    var windows = "[]"
    var schedule: Schedule
    var weekdays: Set<Locale.Weekday> = []

    init(
        _ testDescription: String,
        kind: String,
        cadence: String? = nil,
        mustHappenBy: Int? = nil,
        windows: String = "[]",
        becomes schedule: Schedule,
        weekdays: Set<Locale.Weekday> = []
    ) {
        self.testDescription = testDescription
        self.kind = kind
        self.cadence = cadence
        self.mustHappenBy = mustHappenBy
        self.windows = windows
        self.schedule = schedule
        self.weekdays = weekdays
    }

    var json: Data {
        let fields = [
            #""id":"00000000-0000-0000-0000-000000000001""#,
            #""name":"Gym","icon":"star","kind":"\#(kind)","rank":3"#,
            cadence.map { #""cadence":\#($0)"# },
            mustHappenBy.map { #""mustHappenBy":\#($0)"# },
            #""requirements":{"neededWeather":[],"windows":\#(windows)}"#,
            #""steps":[],"createdAt":815184000"#,
            #""effort":{"feeling":"neutral","mental":"light","physical":"light"}"#,
        ]
        return Data("{\(fields.compactMap { $0 }.joined(separator: ","))}".utf8)
    }
}

private let deadlineSeconds = 815_270_400
private let deadline = Date(timeIntervalSinceReferenceDate: TimeInterval(deadlineSeconds))
private let everyTwoWeeks = #"{"interval":{"_0":{"count":2,"unit":"week"},"countedFrom":{"lastCompletion":{}}}}"#
private let fixedMonthly = #"{"interval":{"_0":{"count":1,"unit":"month"},"countedFrom":{"schedule":{"from":800000000}}}}"#
private let mondayAndThursday = #"{"weekdays":{"_0":["mon","thu"]}}"#
private let threeAWeek = #"{"timesPerWeek":{"_0":3}}"#

private let savedTaskCases: [SavedTaskCase] = [
    SavedTaskCase("interval counted from the last time", kind: "recurring", cadence: everyTwoWeeks, becomes: .repeating(.every(2, .week))),
    SavedTaskCase(
        "interval on a fixed schedule",
        kind: "recurring",
        cadence: fixedMonthly,
        becomes: .repeating(Cadence(interval: Cadence.Interval(count: 1, unit: .month), countedFrom: .schedule(from: Date(timeIntervalSinceReferenceDate: 800_000_000))))
    ),
    SavedTaskCase("times a week is a goal of that target, weekly", kind: "goal", cadence: threeAWeek, becomes: .goal(Goal(target: 3, period: .week))),
    SavedTaskCase(
        "weekdays are every day on those days",
        kind: "recurring",
        cadence: mondayAndThursday,
        becomes: .repeating(.every(1, .day)),
        weekdays: [.monday, .thursday]
    ),
    SavedTaskCase(
        "weekdays keep the other requirements",
        kind: "recurring",
        cadence: mondayAndThursday,
        windows: #"["evening"]"#,
        becomes: .repeating(.every(1, .day)),
        weekdays: [.monday, .thursday]
    ),
    SavedTaskCase("the deadline of a repeating task is dropped", kind: "recurring", cadence: everyTwoWeeks, mustHappenBy: deadlineSeconds, becomes: .repeating(.every(2, .week))),
    SavedTaskCase(
        "the deadline of a repeating task on weekdays is dropped",
        kind: "recurring",
        cadence: mondayAndThursday,
        mustHappenBy: deadlineSeconds,
        becomes: .repeating(.every(1, .day)),
        weekdays: [.monday, .thursday]
    ),
    SavedTaskCase("the deadline of a goal is dropped", kind: "goal", cadence: threeAWeek, mustHappenBy: deadlineSeconds, becomes: .goal(Goal(target: 3, period: .week))),
    SavedTaskCase("a one-time task keeps its deadline", kind: "oneTime", mustHappenBy: deadlineSeconds, becomes: .once(deadline: deadline)),
    SavedTaskCase("a one-time task without a deadline", kind: "oneTime", becomes: .once(deadline: nil)),
    SavedTaskCase("a nap", kind: "rest", becomes: .rest),
]

@Test(arguments: savedTaskCases)
func aSavedTaskLoadsConverted(savedTaskCase: SavedTaskCase) throws {
    let task = try JSONDecoder().decode(TonyTask.self, from: savedTaskCase.json)

    #expect(task.schedule == savedTaskCase.schedule)
    #expect(task.requirements.weekdays == savedTaskCase.weekdays)
    #expect(task.mustHappenBy == { if case .once(let deadline) = savedTaskCase.schedule { deadline } else { nil } }())
}

@Test(arguments: savedTaskCases.filter { $0.kind != "rest" })
func aConvertedTaskKeepsItsOtherFields(savedTaskCase: SavedTaskCase) throws {
    let task = try JSONDecoder().decode(TonyTask.self, from: savedTaskCase.json)

    #expect(task.id == (try Fixtures.identifier(1)))
    #expect(task.name == "Gym")
    #expect(task.rank == 3)
    #expect(task.createdAt == Date(timeIntervalSinceReferenceDate: 815_184_000))
    #expect(task.requirements.windows == (savedTaskCase.windows == "[]" ? [] : [.evening]))
}

@Test(arguments: savedTaskCases)
func aConvertedTaskSavesAndLoadsAgainUnchanged(savedTaskCase: SavedTaskCase) throws {
    let task = try JSONDecoder().decode(TonyTask.self, from: savedTaskCase.json)

    let reloaded = try JSONDecoder().decode(TonyTask.self, from: JSONEncoder().encode(task))

    #expect(reloaded == task)
}
