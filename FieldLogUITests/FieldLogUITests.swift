import XCTest

/// End-to-end check on a real simulator, against the stub started by `./run.sh test`.
/// The stub rejects the first upload of every new visit with a 503, so this exercises
/// the failed -> automatic retry -> synced path without any test hooks in the app.
final class FieldLogUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLogVisitRetriesAfterBlipAndSurvivesRelaunch() throws {
        let app = XCUIApplication()
        if let syncURL = ProcessInfo.processInfo.environment["FIELDLOG_SYNC_URL"] {
            app.launchEnvironment["FIELDLOG_SYNC_URL"] = syncURL
        }
        app.launch()

        let suffix = String(UUID().uuidString.prefix(4))
        let shopName = "Harbour Cafe \(suffix)"
        let note = "Interested in the summer range"

        // 1. Open the form from the toolbar (works with or without existing visits).
        let logButton = app.buttons["logVisitButton"]
        XCTAssertTrue(logButton.waitForExistence(timeout: 15), "Log visit button should be in the toolbar")
        logButton.tap()

        // 2. Fill in the form.
        let nameField = app.textFields["shopNameField"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 10), "Shop name field should appear")
        nameField.tap()
        nameField.typeText(shopName)

        let noteView = app.textViews["noteField"]
        if !noteView.exists {
            app.swipeUp()
        }
        XCTAssertTrue(noteView.waitForExistence(timeout: 5), "Note field should appear")
        noteView.tap()
        noteView.typeText(note)

        let followUp = app.buttons["outcome-follow_up"]
        if !followUp.isHittable {
            app.swipeDown()
        }
        XCTAssertTrue(followUp.waitForExistence(timeout: 5), "Outcome chips should appear")
        followUp.tap()

        let saveButton = app.buttons["saveVisitButton"]
        XCTAssertTrue(saveButton.isEnabled, "Save should be enabled once the shop name is filled")
        saveButton.tap()

        // 3. The visit shows up in today's list straight away.
        XCTAssertTrue(app.staticTexts[shopName].waitForExistence(timeout: 10), "New visit should appear in today's list")
        XCTAssertTrue(app.staticTexts[note].exists, "The note should be shown on the visit card")

        let badge = app.staticTexts["syncBadge-\(shopName)"]
        XCTAssertTrue(badge.waitForExistence(timeout: 5), "The visit should show a sync badge")

        // 4. The stub rejects attempt #1; the store retries automatically and the badge turns green.
        let synced = NSPredicate(format: "label == %@", "Synced")
        let expectation = XCTNSPredicateExpectation(predicate: synced, object: badge)
        let result = XCTWaiter().wait(for: [expectation], timeout: 25)
        XCTAssertEqual(result, .completed, "Visit should sync automatically after the simulated blip (badge was '\(badge.label)')")

        // 5. Kill and relaunch the app: the visit is read back from the phone.
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts[shopName].waitForExistence(timeout: 15), "Visit should still be there after relaunch")
        XCTAssertEqual(app.staticTexts["syncBadge-\(shopName)"].label, "Synced", "Synced state should survive relaunch")
    }
}
