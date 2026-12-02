import XCTest

final class TodayTabUITests: XCTestCase {
    /// A task due today shows in Today, and checking it takes it off.
    @MainActor
    func testATaskShowsInTodayAndLeavesWhenChecked() {
        continueAfterFailure = false
        let name = "UITest Today"
        let app = XCUIApplication.tony(tasks: [.dueToday(name)], now: "08:00")
        app.launch()

        app.buttons["Today"].firstMatch.tap()
        let item = app.descendants(matching: .any)["today-item-\(name)"]
        let check = app.buttons["today-check-\(name)"]
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        for _ in 0..<6 where !check.isHittable {
            app.swipeUp()
        }
        check.tap()
        XCTAssertTrue(item.waitForNonExistence(timeout: 5))
    }

    /// Without calendar access, Today offers to plan around events. The permission sheet opens from it and its close button closes it.
    @MainActor
    func testPlanAroundMyEventsOpensThePermissionSheet() {
        continueAfterFailure = false
        let app = XCUIApplication.tony()
        app.resetAuthorizationStatus(for: .calendar)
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

    /// Before Health is answered, Today's health card opens the Health sheet; closing the sheet keeps the card, its ✕ removes it.
    @MainActor
    func testPlanWithYourSleepOpensTheHealthSheetAndTheCardsCloseRemovesIt() {
        continueAfterFailure = false
        let app = XCUIApplication.tony(tasks: [])
        app.resetAuthorizationStatus(for: .health)
        app.launch()

        let planWithSleep = app.buttons["planWithSleep"]
        let grant = app.buttons["grantPermission"]
        XCTAssertTrue(planWithSleep.waitForExistence(timeout: 5))
        planWithSleep.tap()
        XCTAssertTrue(app.staticTexts["Plan around your energy"].waitForExistence(timeout: 5))
        app.buttons["permissionClose"].tap()
        XCTAssertTrue(grant.waitForNonExistence(timeout: 5))
        XCTAssertTrue(planWithSleep.exists)
        app.buttons["closeHealthCard"].tap()
        XCTAssertTrue(planWithSleep.waitForNonExistence(timeout: 5))
    }

    /// Without notifications, Today offers to turn them on. The permission sheet opens from it and its close button closes it.
    /// UI tests cannot reset notification access, so no test may answer its system prompt: the sheet closes before it.
    @MainActor
    func testTurnOnNotificationsOpensThePermissionSheet() {
        continueAfterFailure = false
        let app = XCUIApplication.tony()
        app.launch()

        let turnOn = app.buttons["turnOnNotifications"]
        let grant = app.buttons["grantPermission"]
        XCTAssertTrue(turnOn.waitForExistence(timeout: 5))
        turnOn.tap()
        XCTAssertTrue(grant.waitForExistence(timeout: 5))
        app.buttons["permissionClose"].tap()
        XCTAssertTrue(grant.waitForNonExistence(timeout: 5))
        XCTAssertTrue(turnOn.exists)
    }

    /// Today's + opens a menu; Add an existing task opens the sheet, picking a task closes it with the task in today, and Done to Already done? takes it off.
    @MainActor
    func testAddAnExistingTaskFromThePlusMenu() {
        continueAfterFailure = false
        let name = "UITest Add"
        let app = XCUIApplication.tony(tasks: [.dueToday(name)], now: "08:00")
        app.launch()

        app.buttons["Today"].firstMatch.tap()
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
    }

    /// The day menu turns Keep today lighter on: a line says so, and its Undo takes it away.
    @MainActor
    func testKeepTodayLighterFromTheDayMenuAndUndo() {
        continueAfterFailure = false
        let app = XCUIApplication.tony(tasks: [.dueToday("UITest Lighter")], now: "08:00")
        app.launch()

        app.buttons["Today"].firstMatch.tap()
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
        let first = "UITest First"
        let second = "UITest Second"
        let app = XCUIApplication.tony(tasks: [.dueToday(first), .dueToday(second)], now: "08:00")
        app.launch()

        app.buttons["Today"].firstMatch.tap()
        let firstItem = app.descendants(matching: .any)["today-item-\(first)"]
        let secondItem = app.descendants(matching: .any)["today-item-\(second)"]
        // A list holds only the rows on screen.
        XCTAssertTrue(firstItem.waitForExistence(timeout: 5))
        for _ in 0..<6 where !secondItem.exists {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(firstItem.exists && secondItem.exists)
        // Both tasks well above the tab bar, so the drag lands on the list, and not under the status bar.
        for _ in 0..<6 where max(firstItem.frame.maxY, secondItem.frame.maxY) > app.frame.height * 0.75 {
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
    }
}
