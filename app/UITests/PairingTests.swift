import XCTest

/// Pairs with a real engine, as a person would, and looks at both screens.
/// `VOCULA_LINK`, `VOCULA_VOICE` and `VOCULA_LINE` describe what that engine holds;
/// .github/workflows/devices.yml sets it up and passes them in.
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
        XCTAssert(app.staticTexts["Connect to your Mac"].waitForExistence(timeout: 60))
        capture("1-connect")

        app.open(link)
        let alert = app.alerts.firstMatch
        XCTAssert(alert.waitForExistence(timeout: 30), "The app did not ask before pairing")
        capture("2-confirm")
        alert.buttons["Connect"].tap()

        // The take's words come from the Mac, so seeing them proves the pinned connection works.
        XCTAssert(app.staticTexts[line].waitForExistence(timeout: 60), "Teach does not show the take")
        let header = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", voice))
        XCTAssert(header.firstMatch.exists, "The header does not name the voice")
        capture("3-teach")

        app.buttons["Speak"].tap()
        XCTAssert(app.staticTexts["What should \(voice) say?"].waitForExistence(timeout: 10))
        capture("4-speak")

        // The pairing is kept in the Keychain.
        app.terminate()
        app.launch()
        XCTAssert(app.staticTexts[line].waitForExistence(timeout: 60), "The pairing was not remembered")

        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
            XCTAssert(app.staticTexts[line].waitForExistence(timeout: 10))
            sleep(2)  // Let the rotation finish before the picture.
            capture("5-teach-landscape")
            app.buttons["Speak"].tap()
            XCTAssert(app.staticTexts["What should \(voice) say?"].waitForExistence(timeout: 10))
            capture("6-speak-landscape")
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
