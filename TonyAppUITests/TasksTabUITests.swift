import XCTest

/// UI tests need XCTest: Swift Testing cannot drive an app.
final class TasksTabUITests: XCTestCase {
    @MainActor
    func testTaskCreatedEditedReorderedAndDeletedSurvivesRelaunch() {
        continueAfterFailure = false
        TasksScreen().runCreateEditReorderDeleteAcrossRelaunches()
    }

    @MainActor
    func testSwipingRightMarksATaskDoneAndLeftDeletesIt() {
        continueAfterFailure = false
        TasksScreen(app: .tony(tasks: [.everyDays(3, "UITest Swipe")])).runSwipes()
    }

    @MainActor
    func testNewTaskGetsItsStepsAndWaitsFromTheCatalogue() {
        continueAfterFailure = false
        TasksScreen().runCatalogueSuggestion()
    }

    @MainActor
    func testASentenceFillsTheTaskForm() {
        continueAfterFailure = false
        TasksScreen().runComposer()
    }

    @MainActor
    func testAGoalIsCreatedFromTheForm() {
        continueAfterFailure = false
        TasksScreen().runCreateGoal()
    }

    @MainActor
    func testTheTaskFormChangesItsValuesInPlace() {
        continueAfterFailure = false
        TasksScreen().runInlineControls()
    }
}

@MainActor
struct TasksScreen {
    let app: XCUIApplication

    init(app: XCUIApplication = .tony()) {
        self.app = app
    }

    func runCreateEditReorderDeleteAcrossRelaunches() {
        app.launch()
        openTasks()
        deleteLeftovers()

        create("UITest Alpha")
        create("UITest Beta")
        XCTAssertLessThan(row("UITest Alpha").frame.minY, row("UITest Beta").frame.minY)

        row("UITest Alpha").tap()
        let name = app.textFields["taskName"]
        // The name wraps onto more lines, so a tap in its middle would put the cursor there: tap at its end.
        name.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Alpha".count) + "Gamma")
        app.buttons["saveTask"].tap()
        XCTAssertTrue(row("UITest Gamma").waitForExistence(timeout: 5))
        XCTAssertFalse(row("UITest Alpha").exists)

        drag("UITest Beta", above: "UITest Gamma")
        XCTAssertTrue(isAbove("UITest Beta", "UITest Gamma"))

        relaunch()
        XCTAssertTrue(row("UITest Gamma").waitForExistence(timeout: 5))
        XCTAssertFalse(row("UITest Alpha").exists)
        XCTAssertLessThan(row("UITest Beta").frame.minY, row("UITest Gamma").frame.minY)

        delete("UITest Beta")
        relaunch()
        XCTAssertTrue(row("UITest Gamma").waitForExistence(timeout: 5))
        XCTAssertFalse(row("UITest Beta").exists)

        delete("UITest Gamma")
    }

    func runSwipes() {
        app.launch()
        openTasks()
        XCTAssertTrue(row("UITest Swipe").waitForExistence(timeout: 5))
        // The row reads as one element, its status chip included.
        let due = app.buttons.matching(NSPredicate(format: "identifier == 'task-UITest Swipe' AND label CONTAINS 'Today'")).firstMatch
        XCTAssertTrue(due.exists)

        row("UITest Swipe").swipeRight()
        app.buttons["Done"].firstMatch.tap()
        let done = app.buttons.matching(NSPredicate(format: "identifier == 'task-UITest Swipe' AND label CONTAINS 'In 3 days'")).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5))

        row("UITest Swipe").swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(row("UITest Swipe").waitForNonExistence(timeout: 5))
    }

    func runCatalogueSuggestion() {
        app.launch()
        openTasks()
        tapAdd()
        compose("UITest laundry")

        XCTAssertTrue(scrollToStep(named: "Load the washing machine"))
        XCTAssertTrue(scrollToStep(named: "Fold"))
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == 'then wait'")).count, 2)

        app.buttons["Cancel"].tap()
        XCTAssertFalse(row("UITest laundry").exists)
    }

    func runComposer() {
        app.launch()
        openTasks()
        tapAdd()
        compose("UITest plants every 5 days")

        XCTAssertEqual(app.textFields["taskName"].value as? String, "UITest plants")
        XCTAssertTrue(app.staticTexts["Every 5 days"].waitForExistence(timeout: 5))

        let icon = app.textFields["taskIcon"]
        icon.tap()
        icon.typeText("🪴")
        XCTAssertEqual(icon.value as? String, "🪴")

        app.buttons["Cancel"].tap()
        XCTAssertFalse(row("UITest plants").exists)
    }

    func runCreateGoal() {
        app.launch()
        openTasks()
        tapAdd()
        compose("UITest gym")

        XCTAssertTrue(app.buttons["repeats"].exists)
        let type = app.buttons["type"]
        type.tap()
        app.buttons["Goal"].tap()
        expectLabel(of: type, toContain: "Goal")
        XCTAssertFalse(app.buttons["repeats"].exists)
        XCTAssertFalse(app.switches["deadline"].exists)
        XCTAssertTrue(app.buttons["goalFrequency"].exists)

        app.buttons["saveTask"].tap()
        let goal = app.buttons.matching(NSPredicate(format: "identifier == 'task-UITest gym' AND label CONTAINS '0 /'")).firstMatch
        XCTAssertTrue(goal.waitForExistence(timeout: 5))

        delete("UITest gym")
    }

    func runInlineControls() {
        app.launch()
        openTasks()
        tapAdd()
        compose("UITest plants every 5 days")

        let repeats = app.buttons["repeats"]
        repeats.tap()
        app.buttons["Every week"].tap()
        expectLabel(of: repeats, toContain: "Every week")

        // Only a task that repeats never has a deadline, and only a task that repeats at an interval has Counted from.
        XCTAssertFalse(app.switches["deadline"].exists)
        let more = app.descendants(matching: .any)["more"].firstMatch
        scrollTo(more)
        more.tap()
        let countedFrom = app.buttons["countedFrom"]
        scrollTo(countedFrom)
        XCTAssertTrue(countedFrom.isHittable)

        for _ in 0..<10 where !(repeats.exists && repeats.isHittable) {
            app.swipeDown()
        }
        repeats.tap()
        app.buttons["Never"].tap()
        expectLabel(of: repeats, toContain: "Never")

        XCTAssertFalse(app.datePickers.firstMatch.exists)
        // The row is a switch that holds the switch itself, at its trailing end.
        app.switches["deadline"].switches.firstMatch.tap()
        XCTAssertTrue(app.datePickers.firstMatch.waitForExistence(timeout: 5))

        XCTAssertTrue(app.navigationBars["New task"].exists)
        app.buttons["Cancel"].tap()
        XCTAssertFalse(row("UITest plants").exists)
    }

    private func expectLabel(of element: XCUIElement, toContain text: String) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", text), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: 5), .completed)
    }

    private func scrollTo(_ element: XCUIElement) {
        for _ in 0..<10 where !(element.exists && element.isHittable) {
            app.swipeUp()
        }
    }

    /// Types the task in the composer and sends it, then waits for the form.
    func compose(_ sentence: String) {
        let field = app.descendants(matching: .any)["taskSentence"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(sentence)
        app.buttons["sendTask"].tap()
        XCTAssertTrue(app.textFields["taskName"].waitForExistence(timeout: 15))
    }

    /// Drags one row past the top edge of another, slowly, and holds it there before letting go.
    /// Dropping on the other row's centre sits on the reorder threshold and fails now and then.
    private func drag(_ name: String, above other: String) {
        let start = row(name).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = row(other).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -0.25))
        start.press(forDuration: 1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.5)
    }

    /// Waits for the list to settle with the first row above the second.
    private func isAbove(_ name: String, _ other: String) -> Bool {
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if row(name).frame.minY < row(other).frame.minY {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return false
    }

    /// Scrolls the editor down until a step with this name is on screen.
    private func scrollToStep(named name: String) -> Bool {
        let step = app.textFields.matching(NSPredicate(format: "value == %@", name)).firstMatch
        for _ in 0..<6 {
            if step.waitForExistence(timeout: 1), step.isHittable {
                return true
            }
            app.swipeUp()
        }
        return step.exists
    }

    func openTasks() {
        app.buttons["Tasks"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["tasksTitle"].waitForExistence(timeout: 15))
    }

    /// The + beside the tabs.
    func tapAdd() {
        app.buttons["Add a task"].firstMatch.tap()
    }

    private func relaunch() {
        app.launch()
        openTasks()
    }

    func row(_ name: String) -> XCUIElement {
        app.buttons["task-\(name)"]
    }

    private func create(_ name: String) {
        tapAdd()
        compose(name)
        app.buttons["saveTask"].tap()
        XCTAssertTrue(row(name).waitForExistence(timeout: 5))
    }

    private func delete(_ name: String) {
        row(name).tap()
        // The button is at the end of the form, which is as long as the task has steps.
        let deleteButton = app.buttons["deleteTask"]
        for _ in 0..<10 where !(deleteButton.waitForExistence(timeout: 1) && deleteButton.isHittable) {
            app.swipeUp()
        }
        deleteButton.tap()
        XCTAssertTrue(row(name).waitForNonExistence(timeout: 5))
    }

    private func deleteLeftovers() {
        let leftovers = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'task-UITest'"))
        while leftovers.count > 0 {
            let name = String(leftovers.firstMatch.identifier.dropFirst("task-".count))
            delete(name)
        }
    }
}
