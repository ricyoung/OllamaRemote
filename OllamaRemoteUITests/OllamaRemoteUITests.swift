import XCTest

final class OllamaRemoteUITests: XCTestCase {
    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // In UI tests it’s important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    @MainActor
    func testExample() throws {
        // UI tests must launch the application that they test.
        let app = XCUIApplication()
        app.launch()

        // Use XCTAssert and related functions to verify your tests produce the correct results.
        XCTAssertTrue(true)
    }

    @MainActor
    func testCaptureOpenClawScreenshots() throws {
        let app = XCUIApplication()
        app.launch()

        let settingsButton = app.navigationBars.buttons["Settings"]
        if !settingsButton.waitForExistence(timeout: 6) {
            let fallback = app.buttons["gear"].firstMatch
            XCTAssertTrue(fallback.waitForExistence(timeout: 3), "Settings button not found")
            fallback.tap()
        } else {
            settingsButton.tap()
        }

        let openClawRow = app.staticTexts["OpenClaw"].firstMatch
        XCTAssertTrue(openClawRow.waitForExistence(timeout: 6), "OpenClaw row not found in Settings")
        openClawRow.tap()

        let connectionHeader = app.staticTexts["Connection"].firstMatch
        XCTAssertTrue(connectionHeader.waitForExistence(timeout: 6), "OpenClaw connection section not visible")
        attachScreenshot(named: "openclaw_provider_config")

        let diagnosticsHeader = app.staticTexts["Diagnostics"].firstMatch
        if !diagnosticsHeader.isHittable {
            app.swipeUp()
            app.swipeUp()
        }

        XCTAssertTrue(diagnosticsHeader.waitForExistence(timeout: 5), "OpenClaw diagnostics section not found")
        attachScreenshot(named: "openclaw_diagnostics")
    }

    /// Needs Ollama running on the Mac at localhost:11434 with at least one model.
    /// Types an http:// host with no port, which must still reach the Port field's 11434.
    @MainActor
    func testLocalOllamaLoadModelsWithHTTPHost() throws {
        let app = XCUIApplication()
        app.launch()

        // A fresh install opens Choose a Model first; close it so Settings can open.
        let chooseModelDone = app.buttons["Done"].firstMatch
        if chooseModelDone.waitForExistence(timeout: 4) {
            chooseModelDone.tap()
        }

        let settingsButton = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 6), "Settings button not found")
        settingsButton.tap()

        let localRow = app.staticTexts["Local Ollama"].firstMatch
        XCTAssertTrue(localRow.waitForExistence(timeout: 6), "Local Ollama row not found in Settings")
        localRow.tap()

        let hostField = app.textFields["Host"].firstMatch
        XCTAssertTrue(hostField.waitForExistence(timeout: 6), "Host field not found")
        // Tap the end of the right-aligned field so the deletes clear the whole host.
        hostField.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)).tap()
        let current = hostField.value as? String ?? ""
        hostField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        hostField.typeText("http://localhost")

        let address = app.staticTexts["Connects to http://localhost:11434"].firstMatch
        XCTAssertTrue(address.waitForExistence(timeout: 3), "Resolved address should use the Port field")
        attachScreenshot(named: "local_ollama_address")

        let loadButton = app.buttons["Load Models"].firstMatch
        scrollUntilHittable(loadButton, in: app)
        loadButton.tap()

        let manualHint = app.staticTexts["If model listing is unavailable, enter the model or agent ID manually."].firstMatch
        let hintGone = NSPredicate(format: "exists == false")
        let wait = expectation(for: hintGone, evaluatedWith: manualHint)
        let error = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Couldn'")).firstMatch
        if XCTWaiter().wait(for: [wait], timeout: 15) != .completed {
            attachScreenshot(named: "local_ollama_load_failed")
            XCTFail("Models did not load: \(error.exists ? error.label : "no error shown")")
            return
        }
        XCTAssertFalse(error.exists, "Unexpected error: \(error.label)")
        attachScreenshot(named: "local_ollama_models_loaded")
    }

    private func scrollUntilHittable(_ element: XCUIElement, in app: XCUIApplication) {
        var attempts = 0
        while !(element.exists && element.isHittable) && attempts < 6 {
            app.swipeUp()
            attempts += 1
        }
    }

    private func attachScreenshot(named name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
