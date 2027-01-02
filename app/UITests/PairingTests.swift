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

        app.launchArguments = ["-welcomed", "YES"]
        app.launch()
        // Without a Mac the app is ready to speak at once. Pairing is a page deep in Settings.
        XCTAssert(app.buttons["Dictate"].waitForExistence(timeout: 60))
        XCTAssert(app.buttons["Settings"].waitForExistence(timeout: 10))
        app.buttons["Settings"].tap()
        XCTAssert(app.buttons["Advanced"].waitForExistence(timeout: 10))
        app.buttons["Advanced"].tap()
        let mac = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Use a Mac'")).firstMatch
        XCTAssert(mac.waitForExistence(timeout: 10))
        mac.tap()
        XCTAssert(app.buttons["Paste the link"].waitForExistence(timeout: 10))
        capture("1-mac")

        // Two recordings made before there was a Mac; the app fills them in, as nobody speaks here.
        let recorded = app.staticTexts["Please call me when the train arrives at the station."]
        app.terminate()
        app.launchArguments = ["-welcomed", "YES", "-show", "teach"]
        app.launch()
        XCTAssert(recorded.waitForExistence(timeout: 60), "The recordings are not listed")
        app.launchArguments = ["-welcomed", "YES"]

        app.open(link)
        let alert = app.alerts.firstMatch
        XCTAssert(alert.waitForExistence(timeout: 30), "The app did not ask before pairing")
        capture("2-confirm")
        alert.buttons["Connect"].tap()

        XCTAssert(app.staticTexts["What should \(voice) say?"].waitForExistence(timeout: 60), "The Mac's voice is not ready")
        capture("3-speak")
        // The take's words come from the Mac, so seeing them proves the pinned connection works.
        showRecordings()
        XCTAssert(app.staticTexts[line].waitForExistence(timeout: 60), "The take is not listed")
        XCTAssert(app.navigationBars[voice].exists, "The page does not name the voice")
        capture("4-recordings")
        showSpeak()
        XCTAssert(app.staticTexts["What should \(voice) say?"].waitForExistence(timeout: 10))

        // The Mac takes the recordings over, and only then are they gone from the device.
        let move = app.buttons["Move"].firstMatch
        XCTAssert(move.waitForExistence(timeout: 10), "The app does not offer to move the recordings")
        move.tap()
        // Named "My voice 2" when an earlier device moved one, and silence is no clean line.
        let moved = app.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH 'My voice' AND label ENDSWITH 'needs one clean reading'")).firstMatch
        XCTAssert(moved.waitForExistence(timeout: 60), "The Mac does not have the voice")
        showRecordings()
        XCTAssert(recorded.waitForExistence(timeout: 60), "The Mac does not have the recordings")
        XCTAssertFalse(move.exists, "The app still offers to move them")
        capture("6-moved")

        // The models are the Mac's: to look at here, and to get there.
        if UIDevice.current.userInterfaceIdiom == .pad {
            app.buttons["Models"].tap()
        } else {
            showSpeak()
            app.buttons["Settings"].tap()
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Voice models'")).firstMatch.tap()
        }
        let listed = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'VoxCPM2'")).firstMatch
        XCTAssert(listed.waitForExistence(timeout: 30), "The Mac's models are not listed")
        capture("9-models")
        listed.tap()
        XCTAssert(app.staticTexts["Good for"].waitForExistence(timeout: 10), "The model has no page")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Get'")).firstMatch.exists, "A phone can start a download")
        capture("10-model")

        // The pairing is kept in the Keychain.
        app.terminate()
        app.launch()
        XCTAssert(app.staticTexts["What should \(voice) say?"].waitForExistence(timeout: 60), "The pairing was not remembered")
        showRecordings()
        XCTAssert(app.staticTexts[line].waitForExistence(timeout: 60))

        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
            XCTAssert(app.staticTexts[line].waitForExistence(timeout: 10))
            sleep(2)  // Let the rotation finish before the picture.
            capture("7-recordings-landscape")
            showSpeak()
            XCTAssert(app.staticTexts["What should \(voice) say?"].waitForExistence(timeout: 10))
            capture("8-speak-landscape")
            XCUIDevice.shared.orientation = .portrait
        }
    }

    /// From a voice's recordings: back on an iPhone, and the page beside it on an iPad.
    private func showSpeak() {
        if UIDevice.current.userInterfaceIdiom == .pad {
            app.buttons["Speak"].firstMatch.tap()
        } else {
            app.navigationBars.buttons.firstMatch.tap()
        }
    }

    private func showRecordings() {
        if UIDevice.current.userInterfaceIdiom == .pad {
            app.buttons["Recordings"].firstMatch.tap()
        } else {
            let add = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add audio to'")).firstMatch
            XCTAssert(add.waitForExistence(timeout: 10))
            add.tap()
        }
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
