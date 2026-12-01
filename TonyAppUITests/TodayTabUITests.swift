import XCTest

final class TodayTabUITests: XCTestCase {
    /// A task with a deadline is always suggested, whatever else is in the store.
    @MainActor
    func testATaskShowsInTodayAndLeavesWhenChecked() {
        continueAfterFailure = false
        let tasks = TasksScreen(arguments: ["-now", "08:00"])
        let app = tasks.app
        let name = "UITest Today"

        // A fresh launch, so the clock is frozen at 8:00 even if an earlier test left the app running.
        app.terminate()
        tasks.openTasks()
        tasks.deleteLeftovers()
        tasks.create(name, hasDeadline: true)

        app.buttons["Today"].firstMatch.tap()
        planTodayIfAsked(app)
        let item = app.descendants(matching: .any)["today-item-\(name)"]
        let check = app.buttons["today-check-\(name)"]
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        for _ in 0..<6 where !check.isHittable {
            app.swipeUp()
        }
        check.tap()
        XCTAssertTrue(item.waitForNonExistence(timeout: 5))

        tasks.openTasks()
        tasks.delete(name)
    }

    /// Without calendar access, Today offers to plan around events. The permission sheet opens from it and its close button closes it.
    @MainActor
    func testPlanAroundMyEventsOpensThePermissionSheet() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .calendar)
        app.launchArguments += ["-AppleLanguages", "(en)"]
        app.launch()

        let planAroundEvents = app.buttons["planAroundEvents"]
        let grant = app.buttons["grantPermission"]
        XCTAssertTrue(planAroundEvents.waitForExistence(timeout: 5))
        planAroundEvents.tap()
        XCTAssertTrue(grant.waitForExistence(timeout: 5))
        XCTAssertEqual(grant.label, "Continue")
        app.buttons["permissionClose"].tap()
        XCTAssertTrue(grant.waitForNonExistence(timeout: 5))
        XCTAssertTrue(planAroundEvents.exists)
    }

    /// Today's + opens a menu; Add an existing task opens the sheet, picking a task closes it with the task in today, and Done to Already done? takes it off.
    @MainActor
    func testAddAnExistingTaskFromThePlusMenu() {
        continueAfterFailure = false
        let tasks = TasksScreen(arguments: ["-now", "08:00"])
        let app = tasks.app
        let name = "UITest Add"

        // A fresh launch, so the clock is frozen at 8:00 even if an earlier test left the app running.
        app.terminate()
        tasks.openTasks()
        tasks.deleteLeftovers()
        tasks.create(name, hasDeadline: true)

        app.buttons["Today"].firstMatch.tap()
        planTodayIfAsked(app)
        app.buttons["addTask"].firstMatch.tap()
        app.buttons["addExistingTask"].firstMatch.tap()
        let row = app.buttons["addToToday-\(name)"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5))
        let item = app.descendants(matching: .any)["today-item-\(name)"]
        XCTAssertTrue(item.waitForExistence(timeout: 5))

        // A popup asks if it is already done; Done takes it off today.
        let alreadyDone = app.alerts.buttons["Done"].firstMatch
        XCTAssertTrue(alreadyDone.waitForExistence(timeout: 5))
        alreadyDone.tap()
        XCTAssertTrue(item.waitForNonExistence(timeout: 5))

        tasks.openTasks()
        tasks.delete(name)
    }

    /// The day menu turns Keep today lighter on: a line says so, and its Undo takes it away.
    @MainActor
    func testKeepTodayLighterFromTheDayMenuAndUndo() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-now", "08:00", "-AppleLanguages", "(en)"]
        app.terminate()
        app.launch()

        app.buttons["Today"].firstMatch.tap()
        planTodayIfAsked(app)
        app.buttons["dayMenu"].firstMatch.tap()
        app.buttons["dayMode-lighter"].firstMatch.tap()
        let undo = app.buttons["undoDayMode"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        undo.tap()
        XCTAssertTrue(undo.waitForNonExistence(timeout: 5))
    }

    /// Swiping the first task left shows Later; dragging it below the next task puts it after that task.
    @MainActor
    func testSwipeLeftShowsLaterAndDraggingMovesATask() {
        continueAfterFailure = false
        let tasks = TasksScreen(arguments: ["-now", "08:00"])
        let app = tasks.app
        let first = "UITest First"
        let second = "UITest Second"

        // A fresh launch, so the clock is frozen at 8:00 even if an earlier test left the app running.
        app.terminate()
        tasks.openTasks()
        tasks.deleteLeftovers()
        tasks.create(first, hasDeadline: true)
        tasks.create(second, hasDeadline: true)

        app.buttons["Today"].firstMatch.tap()
        planTodayIfAsked(app)
        let firstItem = app.descendants(matching: .any)["today-item-\(first)"]
        let secondItem = app.descendants(matching: .any)["today-item-\(second)"]
        // A list holds only the rows on screen.
        XCTAssertTrue(firstItem.waitForExistence(timeout: 5))
        for _ in 0..<6 where !secondItem.exists {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(firstItem.exists && secondItem.exists)
        // Both tasks well above the tab bar, so the drag lands on the list.
        for _ in 0..<6 where max(firstItem.frame.maxY, secondItem.frame.maxY) > app.frame.midY {
            app.swipeUp(velocity: .slow)
        }
        let (upper, lower) = firstItem.frame.minY < secondItem.frame.minY ? (firstItem, secondItem) : (secondItem, firstItem)

        upper.swipeLeft()
        XCTAssertTrue(app.buttons["today-later"].waitForExistence(timeout: 5))
        upper.swipeRight()

        let start = upper.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = lower.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1.25))
        start.press(forDuration: 1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.5)
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline, upper.frame.minY < lower.frame.minY {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        XCTAssertGreaterThan(upper.frame.minY, lower.frame.minY)

        tasks.openTasks()
        tasks.delete(first)
        tasks.delete(second)
    }

    /// Data from earlier runs can leave yesterday's tasks unchecked; then Today waits for the answer before planning.
    private func planTodayIfAsked(_ app: XCUIApplication) {
        let planToday = app.buttons["planToday"]
        if planToday.waitForExistence(timeout: 2) {
            planToday.tap()
        }
    }
}
