import StoreKitTest
import XCTest

/// What a person does on the device alone: make clips, change them, share them, and buy more.
/// Purchases go to Xcode's own test store, described by Vocula.storekit.
final class AloneTests: XCTestCase {
    private let app = XCUIApplication()
    private var store: SKTestSession!

    override func setUpWithError() throws {
        continueAfterFailure = false
        store = try SKTestSession(configurationFileNamed: "Vocula")
        store.resetToDefaultState()
        store.disableDialogs = true
        store.clearTransactions()
    }

    /// The first page shows what the app is for, leads to the box where one types, and never comes back.
    func testWelcomesOnce() {
        app.launchArguments = ["-usesMac", "<false/>", "-welcomed", "NO", "-forgetClips", "YES"]
        app.launch()
        let begin = app.buttons["Start"]
        XCTAssert(begin.waitForExistence(timeout: 60))
        XCTAssertFalse(words.exists)
        capture("alone-0-welcome")
        begin.tap()
        XCTAssert(words.waitForExistence(timeout: 10), "It does not lead to where one types")
        app.terminate()
        app.launchArguments = ["-usesMac", "<false/>"]
        app.launch()
        XCTAssert(words.waitForExistence(timeout: 60), "It came back")
    }

    func testMakesAClipChangesItAndSharesIt() {
        start()
        let first = app.buttons["Dictate"]
        XCTAssert(first.waitForExistence(timeout: 60))
        say("The first clip of the day.")
        app.buttons["Effect: Chipmunk"].tap()
        XCTAssert(app.buttons["Effect: Chipmunk"].wait(for: \.isSelected, toEqual: true, timeout: 20))
        capture("alone-1-effect")
        say("The second one.")
        XCTAssert(app.staticTexts["Your clips"].waitForExistence(timeout: 10), "The first clip is gone")

        // One tap to the system's sheet, and nothing to choose before it.
        app.buttons["Share"].firstMatch.tap()
        XCTAssert(app.otherElements["ActivityListView"].waitForExistence(timeout: 60), "Nothing was exported")
        capture("alone-2-share")
    }

    /// A clip is still there on another day: it plays, its words can be used again, and it can be deleted.
    func testKeepsClips() {
        let line = "Keep this one, because it is long enough to be still playing when somebody looks for the button."
        start()
        say(line)
        restart()
        let kept = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Keep this one,'")).firstMatch
        XCTAssert(kept.waitForExistence(timeout: 60), "The clip was not kept")
        capture("alone-10-kept")
        app.buttons["Clip options"].firstMatch.tap()
        app.buttons["Use the words again"].tap()
        XCTAssertEqual(words.value as? String, line)
        restart()  // An empty box again.
        XCTAssert(kept.waitForExistence(timeout: 60))
        kept.tap()
        XCTAssert(app.buttons["Stop playing"].waitForExistence(timeout: 10), "It does not play")
        XCTAssert(app.buttons["Effect: Normal"].exists)
        say("Another one.")
        app.buttons["Clip options"].firstMatch.tap()
        app.buttons["Delete"].tap()
        XCTAssert(kept.waitForNonExistence(timeout: 10), "It was not deleted")
        restart()
        XCTAssert(app.staticTexts["Your clips"].waitForExistence(timeout: 60))
        XCTAssertFalse(kept.exists, "It came back")
    }

    /// A tone stands in for the person's voice, as a simulator has no microphone.
    func testRecordsAVoiceInOneReading() {
        let text = "The quiet river carried every word back to us. We sat on the old wooden bridge, shared some warm bread, and watched seven small boats drift past the harbour. Nobody wanted to go home yet."
        start(["-language", "en", "-microphone", text])
        XCTAssert(words.waitForExistence(timeout: 60))
        app.buttons["New voice"].firstMatch.tap()
        let record = app.buttons["Record audio"]
        XCTAssert(record.waitForExistence(timeout: 10))
        XCTAssertFalse(record.isEnabled, "Recording is possible before saying whose voice it is")
        app.buttons["This is my voice, or the speaker agreed"].tap()
        record.tap()
        XCTAssert(app.buttons["Done"].waitForExistence(timeout: 20), "It is not recording")
        app.buttons["Start over"].tap()
        XCTAssert(app.buttons["Done"].waitForExistence(timeout: 10), "It does not record again")
        XCTAssertFalse(app.staticTexts["Text 2 of 4"].exists, "Starting over saved the first try")
        capture("alone-4-reading")
        // Nobody taps Done: it stops after the last word, saves, and goes on to the next text.
        XCTAssert(app.staticTexts["Text 2 of 4"].waitForExistence(timeout: 30), "The reading did not end by itself")
        capture("alone-5-read")
        app.buttons["Close"].tap()
        let take = clip(text)
        XCTAssert(take.waitForExistence(timeout: 10), "The recording is not listed")
        app.buttons["Play recording"].firstMatch.tap()
        capture("alone-6-recordings")

        app.buttons["Recording options"].firstMatch.tap()
        app.buttons["Delete"].firstMatch.tap()
        XCTAssert(take.waitForNonExistence(timeout: 10), "The recording was not deleted")

        if UIDevice.current.userInterfaceIdiom == .pad {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Built-in voice'")).firstMatch.tap()
        } else {
            app.navigationBars.buttons.firstMatch.tap()
        }
        XCTAssert(words.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Saved on this device."].exists, "News about a recording is shown where one speaks")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'My voice'")).firstMatch.press(forDuration: 1.2)
        XCTAssert(app.buttons["Delete voice…"].waitForExistence(timeout: 10))
        app.buttons["Delete voice…"].tap()
        XCTAssert(app.buttons["Delete"].waitForExistence(timeout: 10), "It was deleted without asking")
        app.buttons["Delete"].firstMatch.tap()
        XCTAssert(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'My voice'")).firstMatch.waitForNonExistence(timeout: 10))
    }

    /// Choosing one's own voice without a Mac opens its page: it says the voice needs a Mac, plays what was recorded, and records more.
    func testOwnVoicePageWithoutAMac() {
        let text = "The quiet river carried every word back to us. We sat on the old wooden bridge, shared some warm bread, and watched seven small boats drift past the harbour. Nobody wanted to go home yet."
        start(["-language", "en", "-microphone", text, "-show", "teach"])
        // 7.5 s of recordings are too little for a voice, so the button asks for one more line.
        let record = app.buttons["Read one more line"]
        XCTAssert(record.waitForExistence(timeout: 90), "The voice's page did not open")
        XCTAssert(app.descendants(matching: .any)["needs-mac"].firstMatch.exists, "It does not say that a Mac is needed")
        XCTAssert(app.buttons["Use a Mac"].exists, "There is no way to pair a Mac")
        XCTAssertFalse(words.exists, "The built-in voice is offered as the person's own")
        capture("alone-11-own-voice")
        app.buttons["Play recording"].firstMatch.tap()
        XCTAssert(app.buttons["Recording options"].firstMatch.exists)
        record.tap()
        XCTAssert(app.buttons["Done"].waitForExistence(timeout: 20), "It is not recording")
    }

    func testEveryPageOfSettingsOpens() {
        start()
        XCTAssert(words.waitForExistence(timeout: 60))
        app.buttons["Settings"].tap()
        XCTAssert(app.navigationBars["Settings"].waitForExistence(timeout: 10))
        let unlimited = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Unlimited clips'")).firstMatch
        XCTAssert(unlimited.waitForExistence(timeout: 20), "The store offers nothing")
        capture("alone-7-settings")
        unlimited.tap()
        XCTAssert(app.buttons["Restore purchases"].waitForExistence(timeout: 20))
        capture("alone-8-unlimited")
        app.navigationBars.buttons["Settings"].tap()
        app.buttons["Advanced"].tap()
        XCTAssert(app.navigationBars["Advanced"].waitForExistence(timeout: 10))
        capture("alone-9-advanced")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Use a Mac'")).firstMatch.tap()
        XCTAssert(app.buttons["Paste the link"].waitForExistence(timeout: 10))
        app.buttons["Done"].tap()
        XCTAssert(words.waitForExistence(timeout: 10))
    }

    /// Nothing here copies a voice, so the page says what does, and leads there.
    func testModelsSayWhatTheDeviceCanDoAlone() {
        start()
        XCTAssert(words.waitForExistence(timeout: 60))
        if UIDevice.current.userInterfaceIdiom == .pad {
            app.buttons["Models"].tap()
        } else {
            app.buttons["Settings"].tap()
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Voice models'")).firstMatch.tap()
        }
        XCTAssert(app.buttons["Use a Mac"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Compare in my voice"].exists, "There is nothing to compare")
        capture("alone-11-models")
        app.buttons["Use a Mac"].tap()
        XCTAssert(app.buttons["Paste the link"].waitForExistence(timeout: 10), "It does not lead to the Mac")
    }

    func testLifetimeUnlocksClipsForGood() {
        start()
        useUpFreeClips()
        capture("alone-3-limit")
        buy("Lifetime", "Unlock for")
        // What was typed is still there, and is said now.
        XCTAssertEqual(words.value as? String, "One more.")
        app.buttons["speak"].tap()
        XCTAssert(clip("One more.").waitForExistence(timeout: 30), "The purchase did not unlock clips")

        restart()
        say("Still unlocked.")
    }

    func testWeeklyUnlocksClipsUntilItEnds() throws {
        start()
        useUpFreeClips()
        buy("Weekly", "Subscribe for")
        app.buttons["speak"].tap()
        XCTAssert(clip("One more.").waitForExistence(timeout: 30), "The purchase did not unlock clips")

        try store.expireSubscription(productIdentifier: "net.duyet.vocula.weekly")
        XCTAssert(app.buttons["No free clips left today"].waitForExistence(timeout: 30), "The open app did not notice that the weekly plan ended")
        restart()
        XCTAssert(app.buttons["No free clips left today"].waitForExistence(timeout: 60), "Clips are unlocked again after a new start")
        type("After the end.")
        XCTAssert(limit.waitForExistence(timeout: 20), "Clips are still unlocked after the weekly plan ended")
    }

    // MARK: Steps

    /// As on a first start, and without a Mac that another test paired.
    private func start(_ more: [String] = []) {
        app.launchArguments = ["-usesMac", "<false/>", "-welcomed", "YES", "-forgetClips", "YES"] + more
        app.launch()
    }

    private func restart() {
        app.terminate()
        app.launchArguments = ["-usesMac", "<false/>", "-welcomed", "YES"]
        app.launch()
    }

    private var words: XCUIElement { app.descendants(matching: .any)["words"].firstMatch }
    private var limit: XCUIElement { app.staticTexts["Today's 5 free clips are used"] }

    /// The words on screen, not those in the box.
    private func clip(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", text)).firstMatch
    }

    private func type(_ text: String) {
        XCTAssert(words.waitForExistence(timeout: 60))
        words.tap()
        words.typeText(text)
        app.buttons["speak"].tap()
    }

    private func say(_ text: String) {
        type(text)
        XCTAssert(clip(text).waitForExistence(timeout: 30), "“\(text)” was not said")
        XCTAssert(app.buttons["Effect: Normal"].waitForExistence(timeout: 30), "“\(text)” was not finished")
    }

    private func useUpFreeClips() {
        for word in ["One.", "Two.", "Three.", "Four.", "Five."] { say(word) }
        XCTAssert(app.buttons["No free clips left today"].waitForExistence(timeout: 20), "The store offers nothing, or nothing was counted")
        type("One more.")
        XCTAssert(limit.waitForExistence(timeout: 10), "A sixth clip was free")
    }

    private func buy(_ plan: String, _ action: String) {
        let offer = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Vocula \(plan)")).firstMatch
        XCTAssert(offer.waitForExistence(timeout: 20), "\(plan) is not offered")
        offer.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", action)).firstMatch.tap()
        XCTAssert(limit.waitForNonExistence(timeout: 30), "The purchase did not go through")
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
