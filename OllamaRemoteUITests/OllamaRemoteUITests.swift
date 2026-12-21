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

    /// Chats with a thinking model on the Mac's Ollama (mimo-v2.6 streams a `thinking`
    /// field first). Needs Ollama running at localhost:11434 with that model pulled.
    @MainActor
    func testThinkingModelChatOnLocalOllama() throws {
        let app = XCUIApplication()
        app.launch()

        let chooseModelDone = app.buttons["Done"].firstMatch
        if chooseModelDone.waitForExistence(timeout: 4) {
            chooseModelDone.tap()
        }

        let settingsButton = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 6), "Settings button not found")
        settingsButton.tap()

        let localRow = app.staticTexts["Local Ollama"].firstMatch
        XCTAssertTrue(localRow.waitForExistence(timeout: 6), "Local Ollama row not found")
        localRow.tap()

        let loadButton = app.buttons["Load Models"].firstMatch
        scrollUntilHittable(loadButton, in: app)
        loadButton.tap()
        sleep(3)
        attachHierarchy(app, named: "1_models_loaded")

        let picker = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Default Model'")).firstMatch
        scrollUntilHittable(picker, in: app)
        picker.tap()
        sleep(1)
        attachHierarchy(app, named: "2_picker_open")
        // The list is long; search so the model is on screen.
        let search = app.searchFields.firstMatch
        if search.waitForExistence(timeout: 3) {
            search.tap()
            search.typeText("mimo")
        }
        let mimo = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'mimo-v2.6:latest'")).firstMatch
        XCTAssertTrue(mimo.waitForExistence(timeout: 5), "mimo-v2.6 not offered")
        mimo.tap()
        app.navigationBars.buttons["Save"].firstMatch.tap()
        sleep(1)
        attachHierarchy(app, named: "3_saved")

        app.navigationBars["Settings"].buttons["Done"].firstMatch.tap()
        // The model button names the model and opens provider and model choices.
        let chooser = app.buttons["modelChip"].firstMatch
        XCTAssertTrue(chooser.waitForExistence(timeout: 5), "Model button not found")
        chooser.tap()
        sleep(1)
        attachHierarchy(app, named: "4_chooser")
        XCTAssertTrue(app.buttons["Local Ollama"].firstMatch.exists, "Provider list missing from model button")
        app.buttons["Local Ollama"].firstMatch.tap()
        sleep(2)

        let add = app.buttons["New chat"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5), "New chat button not found")
        add.tap()
        sleep(2)
        attachHierarchy(app, named: "5_new_chat")

        // The chat's own title must own the bar, not the inspector's "Details".
        XCTAssertFalse(app.navigationBars.staticTexts["Details"].exists, "Inspector title leaked into the chat bar")

        // iPhone only: the compact header's title menu lists providers, then models.
        let titleMenu = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'New Chat, '")).firstMatch
        guard titleMenu.waitForExistence(timeout: 3), UIDevice.current.userInterfaceIdiom == .phone else { return }
        titleMenu.tap()
        sleep(1)
        attachHierarchy(app, named: "6_title_menu")
        app.buttons["Local Ollama"].firstMatch.tap()
        sleep(2)
        attachHierarchy(app, named: "7_local_ollama")

        let message = app.textFields["Message"].firstMatch.exists
            ? app.textFields["Message"].firstMatch
            : app.textViews["Message"].firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 5), "Message field not found")
        message.tap()
        message.typeText("In one sentence, why is the sky blue?")
        app.buttons["Send message"].firstMatch.tap()

        sleep(3)
        attachHierarchy(app, named: "8_thinking")
        let reasoning = app.staticTexts["Reasoning"].firstMatch
        _ = reasoning.waitForExistence(timeout: 120)
        sleep(5)
        attachHierarchy(app, named: "9_answered")
        let followUps = app.staticTexts["Follow-up questions"].firstMatch
        let gotFollowUps = followUps.waitForExistence(timeout: 120)
        attachHierarchy(app, named: "10_follow_ups")
        XCTAssertTrue(reasoning.exists, "Thinking model reply never showed the Reasoning disclosure")
        XCTAssertTrue(gotFollowUps, "Follow-up questions never appeared")
    }

    /// Wide mode (iPad, unfolded Duo): one title bar with "provider · model" under the
    /// title, the title menu, and Details taking the list's place when space is short.
    /// Screenshots both orientations; needs Ollama at localhost:11434 for models.
    @MainActor
    func testWideModeLayout() throws {
        let app = XCUIApplication()
        app.launch()

        let chooseModelDone = app.buttons["Done"].firstMatch
        if chooseModelDone.waitForExistence(timeout: 4) {
            chooseModelDone.tap()
        }

        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            XCUIDevice.shared.orientation = orientation
            sleep(2)
            let tag = orientation == .portrait ? "portrait" : "landscape"
            attachHierarchy(app, named: "w0_\(tag)_rotated")

            // Once a chat is open, New chat can move into the list's overflow menu;
            // the open chat is enough for the later passes.
            let add = app.buttons["New chat"].firstMatch
            if add.waitForExistence(timeout: 3), add.isHittable {
                add.tap()
                sleep(2)
            }
            attachHierarchy(app, named: "w1_\(tag)_chat")

            let titleMenu = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'New Chat, '")).firstMatch
            XCTAssertTrue(titleMenu.waitForExistence(timeout: 5), "Title menu not found (\(tag))")
            titleMenu.tap()
            sleep(1)
            attachHierarchy(app, named: "w2_\(tag)_title_menu")
            XCTAssertTrue(app.buttons["Local Ollama"].firstMatch.exists, "Provider list missing from title menu (\(tag))")
            app.buttons["Local Ollama"].firstMatch.tap()
            sleep(2)

            let showDetails = app.buttons["Show conversation details"].firstMatch
            if showDetails.waitForExistence(timeout: 3) {
                showDetails.tap()
                sleep(2)
                attachHierarchy(app, named: "w3_\(tag)_details_open")
                app.buttons["Hide conversation details"].firstMatch.tap()
                sleep(2)
                attachHierarchy(app, named: "w4_\(tag)_details_closed")
            } else {
                attachHierarchy(app, named: "w3_\(tag)_no_details_button")
            }
        }
    }

    /// Wide mode with no chat open: the chat column offers a full-size message box
    /// and a model button, and sending from it opens the new chat.
    /// Needs Ollama at localhost:11434 for a model to answer.
    @MainActor
    func testStartScreenStartsChat() throws {
        let app = XCUIApplication()
        app.launch()

        let chooseModelDone = app.buttons["Done"].firstMatch
        if chooseModelDone.waitForExistence(timeout: 4) {
            chooseModelDone.tap()
        }

        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            sleep(2)
            let tag = orientation == .portrait ? "portrait" : "landscape"
            attachHierarchy(app, named: "s0_\(tag)_start")
            XCTAssertTrue(app.staticTexts["Start a New Chat"].firstMatch.exists, "Start screen missing (\(tag))")
            XCTAssertTrue(app.buttons["modelChip"].firstMatch.exists, "Model button missing (\(tag))")
        }

        let field = app.textFields["Message"].firstMatch.exists
            ? app.textFields["Message"].firstMatch
            : app.textViews["Message"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Start screen message box not found")
        field.tap()
        field.typeText("Say hello in five words")
        app.buttons["Send message"].firstMatch.tap()
        sleep(3)
        attachHierarchy(app, named: "s1_chat_opened")
        let titleMenu = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Say hello in five words, '")).firstMatch
        XCTAssertTrue(titleMenu.waitForExistence(timeout: 5), "Sending from the start screen didn't open the chat")
        // With a chat in the list, New chat must still be its own button, not in an overflow menu.
        XCTAssertTrue(app.buttons["New chat"].firstMatch.isHittable, "New chat is hidden in the list's overflow menu")
    }

    /// App Store screenshots: onboarding, start screen (wide) or list (narrow),
    /// the model menu, a real answer and the model setup sheet.
    /// Needs gemma3:4b in Ollama at localhost:11434. Run on fresh simulators.
    @MainActor
    func testAppStoreScreenshots() throws {
        let app = XCUIApplication()
        app.launch()
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        if isPad { XCUIDevice.shared.orientation = .landscapeLeft }
        sleep(3)

        let done = app.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 5) {
            attachScreenshot(named: "01_choose_model")
            done.tap()
            sleep(1)
        }

        // Pick Local Ollama and gemma3:4b from the model button.
        let chip = app.buttons["modelChip"].firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "Model button not found")
        chip.tap()
        sleep(1)
        if app.buttons["Local Ollama"].firstMatch.exists {
            app.buttons["Local Ollama"].firstMatch.tap()
            sleep(3)
            chip.tap()
            sleep(1)
        }
        let choose = app.buttons["Choose Model…"].firstMatch
        XCTAssertTrue(choose.waitForExistence(timeout: 10), "Choose Model missing")
        choose.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5), "Model search missing")
        search.tap()
        search.typeText("gemma3")
        let gemma = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'gemma3:4b'")).firstMatch
        XCTAssertTrue(gemma.waitForExistence(timeout: 5), "gemma3:4b not offered")
        gemma.tap()
        sleep(2)

        attachScreenshot(named: "02_start")
        chip.tap()
        sleep(1)
        attachScreenshot(named: "03_model_menu")
        app.buttons["Add Models and Servers…"].firstMatch.tap()
        sleep(3)
        attachScreenshot(named: "05_model_setup")
        app.buttons["Done"].firstMatch.tap()
        sleep(1)

        let label = isPad ? "Message" : "Ask anything"
        let field = app.textFields[label].firstMatch.exists ? app.textFields[label].firstMatch : app.textViews[label].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "\(label) field not found")
        field.tap()
        field.typeText("Give me three quick tips for better sleep.")
        app.buttons[isPad ? "Send message" : "Start chat"].firstMatch.tap()

        // Wait for the reply to finish streaming.
        let stop = app.buttons["Stop reply"].firstMatch
        _ = stop.waitForExistence(timeout: 20)
        var waited = 0
        while stop.exists && waited < 180 { sleep(2); waited += 2 }
        sleep(4)
        if app.keyboards.firstMatch.exists { app.swipeDown() }
        sleep(1)
        attachScreenshot(named: "04_chat")
    }

    private func attachHierarchy(_ app: XCUIApplication, named name: String) {
        attachScreenshot(named: name)
        let attachment = XCTAttachment(string: app.debugDescription)
        attachment.name = name + "_tree"
        attachment.lifetime = .keepAlways
        add(attachment)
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
