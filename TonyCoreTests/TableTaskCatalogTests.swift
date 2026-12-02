import Foundation
import Testing
@testable import TonyCore

private let english = Locale(identifier: "en_US")
private let french = Locale(identifier: "fr_FR")

private let catalog = TableTaskCatalog(entries: [
    TableTaskCatalog.Entry(
        keywords: ["en": ["laundry"], "fr": ["lessive"]],
        steps: [
            TableTaskCatalog.StepEntry(name: ["en": "Load", "fr": "Remplir"], minutes: 10, gapMinutes: 45),
            TableTaskCatalog.StepEntry(name: ["en": "Fold", "fr": "Plier"], minutes: 15),
        ]
    ),
    TableTaskCatalog.Entry(
        keywords: ["en": ["run"], "fr": ["courir", "course a pied"]],
        steps: [TableTaskCatalog.StepEntry(name: ["en": "Run", "fr": "Courir"], minutes: 45)]
    ),
    TableTaskCatalog.Entry(
        keywords: ["en": ["sheets"], "fr": ["draps"]],
        steps: [TableTaskCatalog.StepEntry(name: ["en": "Change the sheets"], minutes: 20)]
    ),
    TableTaskCatalog.Entry(
        keywords: ["en": ["bed sheets"], "fr": []],
        steps: [TableTaskCatalog.StepEntry(name: ["en": "Strip and remake the bed"], minutes: 25)]
    ),
])

private func stepNames(_ name: String, _ locale: Locale = english) -> [String]? {
    catalog.template(forTaskNamed: name, locale: locale)?.steps.map(\.name)
}

@Test func knownTaskGetsItsStepsWithDurationsAndWaits() {
    let steps = catalog.template(forTaskNamed: "Do the laundry", locale: english)?.steps

    #expect(steps == [
        StepTemplate(name: "Load", duration: 10 * 60, minimumGapToNextStep: 45 * 60),
        StepTemplate(name: "Fold", duration: 15 * 60),
    ])
}

@Test(arguments: [
    (name: "Laundry", expected: ["Load", "Fold"] as [String]?),
    (name: "LAUNDRY!", expected: ["Load", "Fold"]),
    (name: "Go for a run", expected: ["Run"]),
    (name: "Running", expected: ["Run"]),
    (name: "Brunch with Sam", expected: nil),
    (name: "Renew the passport", expected: nil),
    (name: "", expected: nil),
])
func keywordsMatchAtTheStartOfAWord(name: String, expected: [String]?) {
    #expect(stepNames(name) == expected)
}

@Test func frenchNamesAndAccentsAreMatched() {
    #expect(stepNames("Faire la lessive", french) == ["Remplir", "Plier"])
    #expect(stepNames("Course à pied", french) == ["Courir"])
}

@Test func theLongestMatchingKeywordWins() {
    #expect(stepNames("Change the bed sheets") == ["Strip and remake the bed"])
    #expect(stepNames("Wash the sheets") == ["Change the sheets"])
}

@Test func aStepWithoutAFrenchNameFallsBackToEnglish() {
    #expect(stepNames("Changer les draps", french) == ["Change the sheets"])
}

@Test func anotherLanguageUsesTheEnglishKeywords() {
    #expect(stepNames("Laundry", Locale(identifier: "de_DE")) == ["Load", "Fold"])
}

@Test func templateBecomesAStep() throws {
    let template = StepTemplate(name: "Load", duration: 600, minimumGapToNextStep: 2700)
    let id = try Fixtures.identifier(7)

    #expect(template.step(id: id) == Step(id: id, name: "Load", duration: 600, minimumGapToNextStep: 2700))
}

/// The table the app ships, read from the app's sources.
@Test func shippedTableIsCompleteInBothLanguages() throws {
    let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appending(path: "../TonyApp/Catalog/TaskCatalog.json")
    let shipped = try TableTaskCatalog(json: Data(contentsOf: url))

    #expect(!shipped.entries.isEmpty)
    for entry in shipped.entries {
        #expect(entry.keywords["en"]?.isEmpty == false)
        #expect(entry.keywords["fr"]?.isEmpty == false)
        #expect(!entry.steps.isEmpty)
        #expect(entry.effort != nil)
        for step in entry.steps {
            #expect(step.name["en"]?.isEmpty == false)
            #expect(step.name["fr"]?.isEmpty == false)
            #expect(step.minutes > 0)
        }
        #expect(entry.steps.last?.gapMinutes == 0, "A wait sits between two steps")
    }
    #expect(shipped.template(forTaskNamed: "Laundry", locale: english)?.steps.map(\.name) == ["Load the washing machine", "Move to the dryer", "Fold"])
    #expect(shipped.template(forTaskNamed: "Laundry", locale: english)?.steps.map(\.duration) == [600, 300, 3600])
    #expect(shipped.template(forTaskNamed: "Laundry", locale: english)?.steps.map(\.minimumGapToNextStep) == [2700, 3600, 0])
    #expect(shipped.template(forTaskNamed: "Dishwasher", locale: english)?.steps.map(\.minimumGapToNextStep) == [7200, 0])
    #expect(shipped.template(forTaskNamed: "Mop the floor", locale: english)?.steps.map(\.name) == ["Mop the floor"])
    #expect(shipped.template(forTaskNamed: "Faire les courses", locale: french)?.steps.map(\.name) == ["Faire les courses"])
    #expect(shipped.template(forTaskNamed: "Course à pied", locale: french)?.steps.map(\.name) == ["Courir"])
    #expect(shipped.template(forTaskNamed: "Laundry", locale: english)?.effort == Effort(physical: .light, mental: .none, feeling: .tedious))
}
