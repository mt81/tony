import XCTest

final class YouTabUITests: XCTestCase {
    /// The name entered in the You tab reaches the Today headline, and a task can be added from Today.
    @MainActor
    func testTheNameReachesTodayAndATaskCanBeAddedThere() {
        continueAfterFailure = false
        let tasks = TasksScreen(app: .tony(tasks: []))
        let app = tasks.app
        let taskName = "UITest From Today"
        app.launch()

        app.buttons["You"].firstMatch.tap()
        app.buttons["editRoutine"].tap()
        let field = app.textFields["userName"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("UITest Name")
        app.buttons["saveRoutine"].tap()
        XCTAssertTrue(app.staticTexts["UITest Name"].waitForExistence(timeout: 5))

        app.buttons["Today"].firstMatch.tap()
        let headline = app.staticTexts["todayHeadline"]
        XCTAssertTrue(headline.waitForExistence(timeout: 5))
        XCTAssertTrue(headline.label.hasSuffix(", UITest Name"))

        tasks.tapAdd()
        app.buttons["addNewTask"].firstMatch.tap()
        tasks.compose(taskName)
        app.buttons["saveTask"].tap()

        tasks.openTasks()
        XCTAssertTrue(tasks.row(taskName).waitForExistence(timeout: 5))
    }

    /// Before Health is answered, the You tab's Allow Health access opens the Health sheet.
    @MainActor
    func testAllowHealthAccessOpensTheHealthSheet() {
        continueAfterFailure = false
        let app = XCUIApplication.tony(tasks: [])
        app.resetAuthorizationStatus(for: .health)
        app.launch()

        app.buttons["You"].firstMatch.tap()
        let allowHealth = app.buttons["allowHealth"]
        XCTAssertTrue(allowHealth.waitForExistence(timeout: 5))
        for _ in 0..<4 where !allowHealth.isHittable {
            app.swipeUp()
        }
        allowHealth.tap()
        XCTAssertTrue(app.staticTexts["Plan around your energy"].waitForExistence(timeout: 5))
        app.buttons["permissionClose"].tap()
        XCTAssertTrue(allowHealth.waitForExistence(timeout: 5))
    }
}
