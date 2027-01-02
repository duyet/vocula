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

    func testMakesAClipChangesItAndSharesIt() {
        start()
        let first = app.buttons["Dictate"]
        XCTAssert(first.waitForExistence(timeout: 60))
        say("The first clip of the day.")
        app.buttons["Effect: Chipmunk"].tap()
        XCTAssert(app.buttons["Effect: Chipmunk"].wait(for: \.isSelected, toEqual: true, timeout: 20))
        capture("alone-1-effect")
        say("The second one.")
        XCTAssert(app.staticTexts["Earlier"].waitForExistence(timeout: 10), "The first clip is gone")

        app.buttons["Share"].tap()
        XCTAssert(app.buttons["Save to Files"].waitForExistence(timeout: 10))
        app.buttons["Share"].firstMatch.tap()
        XCTAssert(app.otherElements["ActivityListView"].waitForExistence(timeout: 60), "Nothing was exported")
        capture("alone-2-share")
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
        restart()
        type("After the end.")
        XCTAssert(limit.waitForExistence(timeout: 20), "Clips are still unlocked after the weekly plan ended")
    }

    // MARK: Steps

    /// As on a first start, and without a Mac that another test paired.
    private func start() {
        app.launchArguments = ["-usesMac", "<false/>", "-forgetClips", "YES"]
        app.launch()
    }

    private func restart() {
        app.terminate()
        app.launchArguments = ["-usesMac", "<false/>"]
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
        let offer = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", plan)).firstMatch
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
