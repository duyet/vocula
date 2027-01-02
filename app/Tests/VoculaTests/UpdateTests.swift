import XCTest

@testable import Vocula

final class UpdateTests: XCTestCase {
    private func facts(
        running: String = "0.1.5", newest: String? = "0.2.0", official: Bool = true, working: Bool = false,
        dismissed: Set<String> = [], models: [NewModel] = []
    ) -> UpdateFacts {
        UpdateFacts(
            running: running, newest: newest, official: official, working: working, dismissed: dismissed, models: models)
    }

    private let vietnamese = NewModel(id: "vox", name: "Vox", language: "vi")

    func testVersionsCompareByNumberNotByText() {
        XCTAssertTrue(isNewer("0.10.0", than: "0.9.1"))
        XCTAssertFalse(isNewer("0.9.1", than: "0.10.0"))
        XCTAssertFalse(isNewer("0.1.5", than: "0.1.5"))
        XCTAssertFalse(isNewer("1.0", than: "1.0.0"))
        XCTAssertTrue(isNewer("1.0.1", than: "1.0"))
    }

    func testAnOddVersionShowsNothing() {
        for odd in ["", "abc", "1.0-beta", "1..2", "1.2.", "v1.2", "١.٢", "99999999999999999999.0"] {
            XCTAssertFalse(isNewer(odd, than: "0.1.5"), odd)
            XCTAssertFalse(isNewer("9.0.0", than: odd), odd)
            XCTAssertNil(Update.next(facts(newest: odd)), odd)
            XCTAssertNil(Update.next(facts(running: odd)), odd)
        }
    }

    func testANewerAppIsNamed() {
        XCTAssertEqual(Update.next(facts()), .app("0.2.0"))
        XCTAssertNil(Update.next(facts(newest: "0.1.5")))
        XCTAssertNil(Update.next(facts(newest: "0.1.4")))
        XCTAssertNil(Update.next(facts(newest: nil)))
    }

    func testNothingShowsWhileSomethingIsBeingDone() {
        XCTAssertNil(Update.next(facts(working: true)))
        XCTAssertNil(Update.next(facts(working: true, models: [vietnamese])))
    }

    func testNotNowHoldsForThatVersionAndNotForTheNext() {
        let told = facts(dismissed: [Update.app("0.2.0").key])
        XCTAssertNil(Update.next(told))
        var later = told
        later.newest = "0.2.1"
        XCTAssertEqual(Update.next(later), .app("0.2.1"))
    }

    func testACopyThatTheStoreUpdatesStaysSilent() {
        XCTAssertNil(Update.next(facts(official: false)))
    }

    func testTheAppComesBeforeAModel() {
        XCTAssertEqual(Update.next(facts(models: [vietnamese])), .app("0.2.0"))
        let told = facts(dismissed: [Update.app("0.2.0").key], models: [vietnamese])
        XCTAssertEqual(Update.next(told), .model(vietnamese))
        XCTAssertEqual(Update.next(facts(official: false, models: [vietnamese])), .model(vietnamese))
    }

    func testAModelIsHeldBackOnceThePersonSaidNotNow() {
        let told = facts(newest: nil, dismissed: [Update.key(model: "vox")], models: [vietnamese])
        XCTAssertNil(Update.next(told))
    }

    func testAModelNeedsALanguageOfTheVoicesAndADeviceThatRunsIt() {
        let models = [
            ModelFacts(id: "a", name: "A", languages: ["en", "vi"], runs: true, installed: false),
            ModelFacts(id: "b", name: "B", languages: ["ja"], runs: true, installed: false),
            ModelFacts(id: "c", name: "C", languages: ["vi"], runs: false, installed: false),
            ModelFacts(id: "d", name: "D", languages: ["vi", "th"], runs: true, installed: false),
        ]
        XCTAssertEqual(
            Update.newModels(models, languages: ["vi"], dismissed: []),
            [NewModel(id: "a", name: "A", language: "vi"), NewModel(id: "d", name: "D", language: "vi")])
        XCTAssertEqual(
            Update.newModels(models, languages: ["th", "en"], dismissed: [Update.key(model: "a")]),
            [NewModel(id: "d", name: "D", language: "th")])
        XCTAssertEqual(Update.newModels(models, languages: [], dismissed: []), [])
    }

    func testAModelThatIsInstalledIsNotNew() {
        let models = [
            ModelFacts(id: "a", name: "A", languages: ["vi"], runs: true, installed: true),
            ModelFacts(id: "b", name: "B", languages: ["vi"], runs: true, installed: false),
        ]
        XCTAssertEqual(Update.newModels(models, languages: ["vi"], dismissed: []), [NewModel(id: "b", name: "B", language: "vi")])
    }

    private func answer(_ text: String) -> StoreAnswer? { StoreAnswer.read(Data(text.utf8)) }

    func testAppleAnswerIsReadForItsVersionAndPage() {
        let good = #"{"resultCount":1,"results":[{"version":"0.2.0","trackViewUrl":"https://apps.apple.com/us/app/vocula/id1?uo=4"}]}"#
        XCTAssertEqual(answer(good)?.version, "0.2.0")
        XCTAssertEqual(answer(good)?.page.host, "apps.apple.com")
    }

    func testABrokenAnswerShowsNothing() {
        let page = #""trackViewUrl":"https://apps.apple.com/app/id1""#
        for broken in [
            "", "not json", "{}", #"{"resultCount":0,"results":[]}"#, #"{"results":[{"version":"0.2.0"}]}"#,
            #"{"results":[{"version":"soon",\#(page)}]}"#,
            #"{"results":[{"version":"0.2.0","trackViewUrl":"http://apps.apple.com/app/id1"}]}"#,
            #"{"results":[{"version":"0.2.0","trackViewUrl":"https://example.com/app/id1"}]}"#,
            #"{"results":[{"version":"0.2.0","trackViewUrl":"https://apps.apple.com.example.com/id1"}]}"#,
        ] {
            XCTAssertNil(answer(broken), broken)
        }
    }

    func testTheStoreIsAskedAtMostOnceADay() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(due(last: nil, now: now))
        XCTAssertFalse(due(last: now.addingTimeInterval(-3600), now: now))
        XCTAssertFalse(due(last: now.addingTimeInterval(-24 * 3600 + 1), now: now))
        XCTAssertTrue(due(last: now.addingTimeInterval(-24 * 3600), now: now))
        XCTAssertTrue(due(last: now.addingTimeInterval(3600), now: now))  // A clock that was set back.
    }

    func testSettingsSaysWhetherANewerVersionExists() {
        XCTAssertEqual(versionLine(running: "0.1.5", newest: "0.2.0", official: true), "Vocula 0.1.5. 0.2.0 is out.")
        XCTAssertEqual(versionLine(running: "0.1.5", newest: "0.1.5", official: true), "Vocula 0.1.5. Up to date.")
        XCTAssertEqual(versionLine(running: "0.1.5", newest: nil, official: true), "Vocula 0.1.5")
        XCTAssertEqual(versionLine(running: "0.1.5", newest: "soon", official: true), "Vocula 0.1.5")
        XCTAssertEqual(versionLine(running: "0.1.5", newest: "0.2.0", official: false), "Vocula 0.1.5")
    }
}
