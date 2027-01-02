import XCTest

/// Pairs with a real engine, as a person would, and looks at both screens.
/// `VOCULA_LINK`, `VOCULA_VOICE` and `VOCULA_LINE` describe what that engine holds;
/// .github/workflows/ci.yml sets it up and passes them in.
final class PairingTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
    }

    func testPairsThenShowsTheVoice() throws {
        let environment = ProcessInfo.processInfo.environment
        let link = try XCTUnwrap(environment["VOCULA_LINK"].flatMap { URL(string: $0) }, "VOCULA_LINK is not set")
        let voice = try XCTUnwrap(environment["VOCULA_VOICE"])
        let line = try XCTUnwrap(environment["VOCULA_LINE"])

        app.launch()
        XCTAssert(app.buttons["Start"].waitForExistence(timeout: 60))
        capture("0-welcome")
        app.buttons["Start"].tap()

        // Without a Mac the app is ready to speak, and pairing is a page in Settings.
        XCTAssert(app.buttons["Generate speech"].waitForExistence(timeout: 10))
        app.buttons["Settings"].firstMatch.tap()
        let mac = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Use with a Mac'")).firstMatch
        XCTAssert(mac.waitForExistence(timeout: 10))
        mac.tap()
        XCTAssert(app.staticTexts["Turn it on."].waitForExistence(timeout: 10))
        capture("1-mac")

        // Two recordings made before there was a Mac; the app fills them in, as nobody speaks here.
        let recorded = app.staticTexts["Please call me when the train arrives at the station."]
        app.terminate()
        app.launchArguments = ["-show", "teach"]
        app.launch()
        XCTAssert(recorded.waitForExistence(timeout: 60), "The recordings are not listed")
        app.launchArguments = []

        app.open(link)
        let alert = app.alerts.firstMatch
        XCTAssert(alert.waitForExistence(timeout: 30), "The app did not ask before pairing")
        capture("2-confirm")
        alert.buttons["Connect"].tap()

        app.buttons["Teach"].firstMatch.tap()
        // The take's words come from the Mac, so seeing them proves the pinned connection works.
        XCTAssert(app.staticTexts[line].waitForExistence(timeout: 60), "Teach does not show the take")
        let header = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", voice))
        XCTAssert(header.firstMatch.exists, "The header does not name the voice")
        capture("3-teach")

        app.buttons["Speak"].firstMatch.tap()
        XCTAssert(app.staticTexts["What should \(voice) say?"].waitForExistence(timeout: 10))
        capture("4-speak")

        // The Mac takes the recordings over, and only then are they gone from the device.
        let move = app.buttons["Move"].firstMatch
        XCTAssert(move.exists, "The app does not offer to move the recordings")
        capture("5-offer")
        move.tap()
        app.buttons["Teach"].firstMatch.tap()
        XCTAssert(recorded.waitForExistence(timeout: 60), "The Mac does not have the recordings")
        XCTAssert(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'My voice'")).firstMatch.exists)
        XCTAssertFalse(move.exists, "The app still offers to move them")
        capture("6-moved")

        // The pairing is kept in the Keychain.
        app.terminate()
        app.launch()
        XCTAssert(app.buttons["Teach"].firstMatch.waitForExistence(timeout: 60))
        app.buttons["Teach"].firstMatch.tap()
        XCTAssert(app.staticTexts[line].waitForExistence(timeout: 60), "The pairing was not remembered")

        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
            XCTAssert(app.staticTexts[line].waitForExistence(timeout: 10))
            sleep(2)  // Let the rotation finish before the picture.
            capture("7-teach-landscape")
            app.buttons["Speak"].firstMatch.tap()
            XCTAssert(app.staticTexts["What should \(voice) say?"].waitForExistence(timeout: 10))
            capture("8-speak-landscape")
            XCUIDevice.shared.orientation = .portrait
        }
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
