import AVFoundation
import Security
import XCTest

@testable import Vocula

final class PairingTests: XCTestCase {
    private let token = String(repeating: "a", count: 32)
    private let cert = String(repeating: "0", count: 64)

    func testOnlyALocalMacIsAccepted() {
        let good = "vocula://pair?host=my-mac.local&port=47822&token=\(token)&cert=\(cert)"
        XCTAssertEqual(Pairing(link: good)?.host, "my-mac.local")
        XCTAssertNil(Pairing(link: good.replacingOccurrences(of: "my-mac.local", with: "example.com")))
        // Loopback is for the simulator only, so this build refuses it.
        XCTAssertNil(Pairing(link: good.replacingOccurrences(of: "my-mac.local", with: "127.0.0.1")))
        XCTAssertNil(Pairing(link: good.replacingOccurrences(of: "47822", with: "0")))
        XCTAssertNil(Pairing(link: "https://example.com"))
    }

    /// Anyone on the network can answer at the Mac's name, so only the certificate from the link will do.
    func testOnlyTheCertificateInTheLinkIsTrusted() throws {
        let pin = PinnedCertificate("8eabc8ba7056aa5ab3134df2d09e6cccda2a796a1b53a40b6a0cbe440902426d")
        XCTAssertTrue(pin.accepts(try trust(Self.mac)))
        XCTAssertFalse(pin.accepts(try trust(Self.other)))
        // The Mac's certificate is public, so a stranger could send it along behind their own.
        XCTAssertFalse(pin.accepts(try trust(Self.other, Self.mac)))
    }

    private func trust(_ certificates: String...) throws -> SecTrust {
        let chain = try certificates.map {
            try XCTUnwrap(SecCertificateCreateWithData(nil, XCTUnwrap(Data(base64Encoded: $0)) as CFData))
        }
        var trust: SecTrust?
        SecTrustCreateWithCertificates(chain as CFArray, SecPolicyCreateBasicX509(), &trust)
        return try XCTUnwrap(trust)
    }

    private static let mac = """
        MIIBdDCCARmgAwIBAgIUIE5vfXJz4oz/YmzjoUN/JtW5NYcwCgYIKoZIzj0EAwIwDjEMMAoGA1UEAwwDbWFjMCAXDTI3MDEwMjEw\
        MjgxMFoYDzIxMjYxMjA5MTAyODEwWjAOMQwwCgYDVQQDDANtYWMwWTATBgcqhkjOPQIBBggqhkjOPQMBBwNCAATphQUJTaZMvN7X\
        UFp42cAqW2kOshbKVe6HjmkkG5Bwzher8o6SBT728wuIgZpR7vjDFFGiT4KLudCP5VTEP+Sfo1MwUTAdBgNVHQ4EFgQUjKazohPT\
        Ia0vRnVDc7wVz4T9jmIwHwYDVR0jBBgwFoAUjKazohPTIa0vRnVDc7wVz4T9jmIwDwYDVR0TAQH/BAUwAwEB/zAKBggqhkjOPQQD\
        AgNJADBGAiEAtOhKO7EVvzXNMqKJiLrZQafBK4Zmf7Sa+8o+vt77SPUCIQC7WxaRrs96ITe/0TQy1LYTvmcMC2tcLx2vUV7a38qt\
        3Q==
        """
    private static let other = """
        MIIBdjCCAR2gAwIBAgIUYrcJdVjBXcdF+Q2NYOBAeWejF5cwCgYIKoZIzj0EAwIwEDEOMAwGA1UEAwwFb3RoZXIwIBcNMjcwMTAy\
        MTAyODEwWhgPMjEyNjEyMDkxMDI4MTBaMBAxDjAMBgNVBAMMBW90aGVyMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEkC0QRyIR\
        ALjYaqRPKzG2pSyZMGHFQVHHl+PL7r1cElLKnKTFM0vHVCFA/bUvMU9VZ5JEGqYopTVn4giOU4X3L6NTMFEwHQYDVR0OBBYEFFzO\
        XfrCRkINSJKmtlPCtz9HUFbKMB8GA1UdIwQYMBaAFFzOXfrCRkINSJKmtlPCtz9HUFbKMA8GA1UdEwEB/wQFMAMBAf8wCgYIKoZI\
        zj0EAwIDRwAwRAIgBnV/bWQR+V/x8Qwh7KQr46aW7q2LWLx+W72nDOMs3FACIFQWcTQi1EoTuXaXE2ymD858mBGZ3xDvYKv/YBAL\
        pRmh
        """
}

final class ExportTests: XCTestCase {
    func testClipNamesAreSafeFileNames() {
        XCTAssertEqual(clipName(voice: "Me", text: "a/b: c? d e f", effect: .cave), "Me - ab c d e - Cave")
    }

    /// Every effect in every format makes a readable file at least as long as the speech.
    func testEveryEffectRendersInEveryFormat() throws {
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("vocula-test.wav")
        try? FileManager.default.removeItem(at: source)
        try writeTone(to: source, seconds: 1)
        for effect in VoiceEffect.allCases {
            for format in AudioFormat.allCases {
                let output = try renderClip(source, effect: effect, format: format, name: "test-\(effect.rawValue)")
                let file = try AVAudioFile(forReading: output)
                let seconds = Double(file.length) / file.processingFormat.sampleRate
                XCTAssertGreaterThanOrEqual(seconds, 0.99, "\(effect) \(format)")
            }
        }
    }

    private func writeTone(to url: URL, seconds: Double) throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1))
        let frames = AVAudioFrameCount(seconds * format.sampleRate)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        for index in 0..<Int(frames) { buffer.floatChannelData![0][index] = 0.2 * sin(Float(index) * 0.026) }
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
    }
}

final class LanguageTests: XCTestCase {
    func testAnEmojiDoesNotMakeShortTextEnoughToJudge() {
        XCTAssertNil(Language.detect("Ok 👍", among: ["en", "vi", "ja"]))
        XCTAssertEqual(Language.detect("こんにちは", among: ["en", "vi", "ja"]), "ja")
    }
}

final class RecordingTests: XCTestCase {
    private func take(
        _ id: String, _ seconds: Double = 6, noise: Double? = 36, words: String = "Words", issue: String? = nil
    ) -> Take {
        Take(id: id, transcript: words, language: "en", path: "/\(id).wav",
             quality: Quality(seconds: seconds, issue: issue, levelDb: noise.map { _ in -20 }, snrDb: noise, clipped: noise.map { _ in 0 }))
    }

    /// As the engine describes it: what can be used counts, and `used` is what it picked.
    private func voice(_ takes: [Take], used: [String]? = nil) -> Voice {
        let usable = takes.filter { $0.quality.issue == nil }
        return Voice(
            id: "v", name: "V", takes: takes, cleanSeconds: usable.reduce(0) { $0 + $1.quality.seconds },
            ready: !usable.isEmpty, reference: ["en": used ?? usable.map(\.id), "": []], minSeconds: 5, bestSeconds: 12)
    }

    func testEachRecordingGetsTheWordItsMeasuresSay() {
        XCTAssertEqual(take("a", noise: 30).quality.check, .clean)
        XCTAssertEqual(take("a", noise: 29.9).quality.check, .noisy)
        XCTAssertEqual(take("a", noise: 50, issue: "Too quiet. Move closer to the microphone.").quality.check, .unused)
    }

    /// An iPhone alone measures nothing, so no number may stand there, and a list from an older version still opens.
    func testARecordingNobodyCheckedShowsNoNumber() throws {
        let old = try JSONDecoder().decode(Quality.self, from: Data(#"{"seconds": 3, "score": 0}"#.utf8))
        XCTAssertEqual(old.check, .unchecked)
        XCTAssertTrue(old.measures.isEmpty)
    }

    func testMeasuresAreRoundedAgainstTheRecording() {
        let noisy = take("a", noise: 29.9).quality.measures[1]
        XCTAssertEqual(noisy.value, "29 dB")  // Never "30 dB" beside "Some noise".
        XCTAssertFalse(noisy.good.contains(noisy.at))
        XCTAssertTrue(take("a", noise: 30).quality.measures[1].good.contains(0.6))
    }

    func testTheFirstThingThatAppliesIsNext() {
        let short = take("short", 1, issue: "Too short. Read the whole line.")
        func next(_ takes: [Take], used: [String]? = nil) -> NextStep { voice(takes, used: used).nextStep(in: "en") }
        XCTAssertEqual(next([]), .record)
        XCTAssertEqual(next([short]), .record)
        XCTAssertEqual(next([take("a", 4.9, noise: 25, words: "")]), .more)
        XCTAssertEqual(next([take("a", 11.9, noise: 25, words: "")]), .better)
        XCTAssertEqual(next([take("a", noise: 25), take("b", words: "")]), .write(take: "b"))
        XCTAssertEqual(next([take("a"), take("b", noise: 25)]), .again(take: "b"))
        // What the model does not hear needs no work.
        XCTAssertEqual(next([take("a", 12), take("b", noise: 25), take("c", words: "")], used: ["a"]), .hear)
    }

    /// The engine picks, in its order; the app only shows it.
    func testTheStripIsWhatTheEnginePicked() {
        let some = voice([take("a"), take("b"), take("c")], used: ["c", "a"])
        XCTAssertEqual(some.heard(in: "en").map(\.id), ["c", "a"])
        XCTAssertTrue(some.uses(some.takes[0], in: "fr"))  // For its own language.
        XCTAssertFalse(some.uses(some.takes[1], in: "en"))
    }
}

/// One sentence by several models, heard without their names first.
@MainActor
final class CompareTests: XCTestCase {
    private func build(_ id: String, gb: Double = 2, installed: Bool = true, standard: Bool = false, words: Bool = false) -> Build {
        Build(
            id: id, label: "8-bit", name: "Model \(id)", default: standard, bytes: gb * 1e9, state: "ready", installed: installed,
            newest: true, left: 0, done: 0, words: words)
    }

    private func catalogue(_ models: [(build: Build, languages: [String])]) -> Catalogue {
        Catalogue(
            free: 0,
            models: models.map { model in
                Listing(
                    id: model.build.id, name: "", maker: "", released: "", summary: "", goodFor: [], notGoodFor: [],
                    languages: model.languages, licence: .init(id: "", commercial: "yes"), builds: [model.build])
            },
            downloads: [])
    }

    private func voice(_ model: String? = nil, words: String = "Hello there.") -> Voice {
        let take = Take(id: "t", transcript: words, language: "en", path: "", quality: Quality(seconds: 5, issue: nil))
        return Voice(id: "v", name: "V", takes: [take], cleanSeconds: 5, ready: true, reference: ["en": ["t"]], model: model)
    }

    private let names = ["one": 3.0, "two": 1.0, "three": 2.0]

    /// "one" and "two" spoke, and "three" failed with its name in the reason.
    private func round(ends: Bool = true) -> Round {
        var round = Round("Hi.", by: names.map { build($0, gb: $1) })
        for (index, clip) in round.clips.enumerated() {
            round.take(clip.build.id == "three" ? .failed("Model three needs words.") : .made(.tone(0), seconds: 11), at: index)
        }
        if ends { round.end() }
        return round
    }

    private func letter(of id: String, in round: Round) -> String { round.clips.first { $0.build.id == id }!.letter }

    /// All that the page shows and reads out comes from these.
    private func says(_ round: Round) -> String {
        "\(round.title) \(round.progress) \(round.hint(["Model one": 2])) \(round.rows)"
    }

    func testNothingGivesAModelAwayBeforeTheNames() {
        let working = round(ends: false)
        var listening = round()
        listening.choose(.one("A"))
        for round in [working, listening] {
            for clue in ["Model", "two", "three", "8-bit", "GB", "11", "needs"] {
                XCTAssertFalse(says(round).contains(clue), "\(clue) in \(says(round))")
            }
            XCTAssertNil(round.winner)
            XCTAssertEqual(round.rows.map(\.id), ["A", "B", "C"])  // A pick moves nothing yet.
        }
        XCTAssertTrue(says(listening).contains("\(letter(of: "three", in: listening)) could not say this"))
        listening.choose(.one(letter(of: "one", in: listening)))
        listening.show()
        for clue in ["Model one", "Model two", "Model three", "3.0 GB", "11 s", "needs words"] {
            XCTAssertTrue(says(listening).contains(clue), clue)
        }
    }

    func testTheNamesWaitForAPickAndForTheLastClip() {
        var round = round(ends: false)
        round.choose(.one("A"))
        round.show()
        XCTAssertEqual(round.phase, .making)
        round = self.round()
        round.show()
        XCTAssertEqual(round.phase, .listening)
        round.choose(.same)
        round.show()
        XCTAssertEqual(round.phase, .shown)
        round.choose(.one("A"))  // Too late: the names are known.
        XCTAssertEqual(round.pick, .same)
    }

    func testThePickComesFirstWithItsName() {
        var round = round()
        let letter = letter(of: "two", in: round)
        round.choose(.one(letter))
        round.show()
        XCTAssertEqual(round.title, "You picked Model two")
        XCTAssertEqual(round.winner?.build.id, "two")
        XCTAssertEqual(round.rows[0], .init(
            id: letter, title: "Model two", detail: "Your pick. Was \(letter). Took 11 s", size: "1.0 GB", picked: true, plays: true))
        XCTAssertEqual(
            round.hint(["Model one": 1, "Model two": 2]),
            "Your picks so far: Model two 2, Model one 1. One sentence is luck, three are a choice.")
    }

    func testAfterTheSameTheSmallestIsEnough() {
        var round = round()
        round.choose(.same)
        round.show()
        XCTAssertEqual(round.title, "They sound the same to you")
        XCTAssertEqual(round.hint([:]), "Then the smallest is enough: Model two, 1.0 GB.")
        XCTAssertEqual(round.rows.map(\.id), ["A", "B", "C"])
        XCTAssertFalse(round.rows.contains(where: \.picked))
    }

    func testStoppingKeepsTheClipsThatAreDone() {
        var round = Round("Hi.", by: names.map { build($0, gb: $1) })
        XCTAssertEqual(round.progress, "Making A, 1 of 3")
        round.take(.made(.tone(0), seconds: 1), at: 0)
        round.take(.made(.tone(0), seconds: 1), at: 1)
        XCTAssertEqual(round.progress, "Making C, 3 of 3")
        round.end()
        XCTAssertEqual(round.rows.map(\.id), ["A", "B"])
        XCTAssertEqual(round.phase, .listening)

        round = Round("Hi.", by: names.map { build($0, gb: $1) })
        round.take(.made(.tone(0), seconds: 1), at: 0)
        round.choose(.one("A"))
        round.end()
        XCTAssertEqual(round.title, "It takes two clips to compare")
        XCTAssertNil(round.winner)  // One clip alone wins nothing.
    }

    func testEveryOrderComesUp() {
        let orders = (0..<300).map { _ in Round("Hi.", by: names.map { build($0, gb: $1) }).clips.map(\.build.id) }
        XCTAssertEqual(Set(orders).count, 6)
    }

    func testAModelThatCannotSayItIsLeftOutWithTheReason() {
        let all = catalogue([
            (build("both", standard: true), ["en", "vi"]), (build("words", words: true), ["en"]), (build("plain"), ["en"]),
            (build("away", installed: false), ["en", "vi", "fr"]),
        ])
        XCTAssertEqual(all.compared, ["en"])  // Only one that is here speaks Vietnamese.
        let known = all.contest(for: voice("plain"), in: "en")
        XCTAssertEqual(known.models.map(\.id), ["plain", "both", "words"])  // The voice's own first.
        XCTAssertTrue(known.out.isEmpty)
        let wordless = all.contest(for: voice(words: ""), in: "en")
        XCTAssertEqual(wordless.models.map(\.id), ["both", "plain"])
        XCTAssertEqual(wordless.out.map { "\($0.build.id) \($0.why)" }, ["words needs the words of your recordings"])
        XCTAssertEqual(all.contest(for: voice(), in: "vi").out.map(\.why), Array(repeating: "does not speak Tiếng Việt", count: 2))
        let five = catalogue((1...5).map { (build("\($0)", standard: $0 == 5), ["en"]) })
        XCTAssertEqual(five.contest(for: voice(), in: "en").models.map(\.id), ["5", "1", "2", "3"])
        XCTAssertEqual(five.contest(for: voice(), in: "en").out.map(\.build.id), ["4"])
    }

    /// A model that gets to repeat its reference has an easy time.
    func testTheSentenceIsNotOneOfTheRecordings() {
        let lines = Lines.all["fr"]!
        for _ in 0..<50 {
            XCTAssertEqual(Lines.sentence(in: "fr", unlike: [lines.dropFirst().joined(separator: " ")]), lines[0])
        }
        XCTAssertNil(Lines.sentence(in: "km", unlike: []))
    }

    /// A pick counts once, with the names, and for the voice it was made for.
    func testPicksAreCountedOnce() {
        let model = AppModel()
        model.rehearseComparison("compare-blind")
        XCTAssertEqual(model.picks["stage"], ["voxcpm2-8bit": 2, "chatterbox": 1])
        model.showNames()
        model.showNames()
        XCTAssertEqual(model.picks["stage"], ["voxcpm2-8bit": 3, "chatterbox": 1])
        XCTAssertEqual(AppModel().picks["stage"], model.picks["stage"])  // Also after the app was closed.
        XCTAssertNil(model.voice?.model)  // Only the button changes the voice.
        model.selection = "mai"
        XCTAssertNil(model.comparison)
        UserDefaults.standard.removeObject(forKey: "picks")
    }

    /// The same words at another volume, and with pauses, come out equally loud.
    func testClipsBecomeEquallyLoud() throws {
        func speech(_ volume: Float, pause: Int) throws -> AVAudioPCMBuffer {
            let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1))
            let clip = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(24000 + pause)))
            clip.frameLength = clip.frameCapacity
            for frame in 0..<Int(clip.frameLength) { clip.floatChannelData![0][frame] = frame < 24000 ? volume * sin(Float(frame) * 0.1) : 0 }
            return clip
        }
        func loudest(_ clip: AVAudioPCMBuffer) -> Float { Player.peaks(clip, count: 1)[0] }
        let loud = try speech(0.9, pause: 0), quiet = try speech(0.02, pause: 48000)
        loud.even()
        quiet.even()
        XCTAssertEqual(loudest(loud), loudest(quiet), accuracy: 0.001)
        XCTAssertEqual(20 * log10(loudest(loud) / sqrt(2)), -24, accuracy: 0.1)
        let click = try speech(0.0001, pause: 0)
        click.floatChannelData![0][5] = 0.5
        click.even()
        XCTAssertLessThanOrEqual(loudest(click), 1)
        let silence = try speech(0, pause: 0)
        silence.even()
        XCTAssertEqual(loudest(silence), 0)
    }

    /// A clip of a comparison must not end the stream that brings the next one.
    func testOnlyTheLastEventEndsAJob() throws {
        func event(_ name: String) throws -> SpeechEvent {
            try JSONDecoder().decode(SpeechEvent.self, from: Data(#"{"event": "\#(name)", "index": 1, "path": "/a.wav", "took": 8.5}"#.utf8))
        }
        XCTAssertEqual(try event("clip").took, 8.5)
        XCTAssertEqual(try ["audio", "clip", "done", "error"].map { try event($0).last }, [false, false, true, true])
    }
}

/// What the Models page says, and what it offers to do.
final class LibraryTests: XCTestCase {
    private func build(
        _ id: String, gb: Double = 2, state: String = "missing", installed: Bool = false, newest: Bool? = nil,
        standard: Bool = false, lack: String? = nil, error: String? = nil, likeness: [String: Double] = [:]
    ) -> Build {
        Build(
            id: id, label: id, name: lack == "vocula" ? nil : id, default: standard, bytes: gb * 1e9, state: state,
            installed: installed, newest: newest ?? installed, left: 1e9, done: 1.2e9, error: error,
            lack: lack.map { .init(what: $0, text: "Lacks \($0).") },
            measured: likeness.map {
                .init(metric: "likeness", method: "likeness-1", language: $0.key, value: $0.value, device: "Mac", date: "2027-01-02")
            })
    }

    private func model(
        _ name: String, _ builds: [Build], languages: [String] = ["en"], released: String = "2026-01-01",
        downloads: Int? = nil, commercial: String = "yes", withdrawn: String? = nil
    ) -> Listing {
        Listing(
            id: name, name: name, maker: "", released: released, summary: "", goodFor: [], notGoodFor: [],
            languages: languages, licence: .init(id: "", commercial: commercial),
            popularity: downloads.map { .init(downloads: $0, seen: "") }, withdrawn: withdrawn.map { .init(reason: $0) },
            builds: builds)
    }

    private func voice(_ name: String, _ model: String? = nil, speaks language: String = "en") -> Voice {
        let take = Take(id: "t", transcript: "", language: language, path: "", quality: Quality(seconds: 5, issue: nil))
        return Voice(id: name, name: name, takes: [take], cleanSeconds: 5, ready: true, reference: [:], model: model)
    }

    private func standing(
        _ build: Build, _ voices: [Voice] = [], of listing: Listing? = nil, online: Bool = true, arrived: Bool = false, sized: Bool = true,
        afar: Bool = false
    ) -> Standing {
        let listing = listing ?? model("m", [build])
        let standard = model("s", [self.build("standard", installed: true, standard: true)])
        let all = Catalogue(free: 0, models: [standard, listing], downloads: [])
        return Standing(build, of: listing, in: all, voices: voices, online: online, left: "soon done", arrived: arrived, sized: sized, afar: afar)
    }

    /// An iPhone or iPad sees what its Mac has. It never offers to get, stop, update or remove anything there.
    func testARowOnAPhoneOnlyLooks() {
        func says(_ build: Build, for voices: [Voice] = [], of listing: Listing? = nil, _ text: String, opens: Bool = true) {
            let standing = standing(build, voices, of: listing, afar: true)
            XCTAssertEqual(standing.text, text)
            XCTAssertEqual(standing.act, opens ? .open : nil, text)
        }
        for state in ["missing", "stopped", "failed"] { says(build("a", state: state), "2.0 GB, not on your Mac") }
        says(build("a", lack: "space"), "2.0 GB, not on your Mac")
        says(build("a", lack: "memory"), "Lacks memory.")
        says(build("a", lack: "vocula"), "Lacks vocula.")
        says(build("a", state: "waiting"), "Waits for the other download", opens: false)
        says(build("a", state: "downloading"), "1.2 of 2.0 GB, soon done", opens: false)
        let me = [voice("Me", "a")]
        says(build("a", installed: true), "2.0 GB")
        says(build("a", installed: true), for: me, "2.0 GB. Speaks for Me", opens: false)
        let old = build("a", installed: true, newest: false)
        says(old, for: me, "2.0 GB. Speaks for Me", opens: false)
        says(old, for: me, of: model("m", [old], withdrawn: "Its licence changed."),
            "No longer offered. Its licence changed. Your copy still works.")
    }

    /// Vocula sells clips on an iPhone, which some licences do not allow.
    func testAPhoneLeavesOutModelsThatAreNotForCommercialUse() {
        let all = Catalogue(
            free: 0,
            models: [
                model("free", [build("free", standard: true)]), model("own", [build("own")], commercial: "no"),
                model("unknown", [build("unknown")], commercial: "maybe"),
            ], downloads: [])
        XCTAssertEqual(all.forSale([]).models.map(\.id), ["free"])
        XCTAssertEqual(all.forSale([voice("Me", "own")]).models.map(\.id), ["free", "own"], "It was chosen on the Mac")
    }

    func testARowOffersTheOneThingToDo() {
        func says(_ standing: Standing, _ text: String, _ act: Standing.Act?) {
            XCTAssertEqual(standing.text, text)
            XCTAssertEqual(standing.act, act, text)
        }
        says(standing(build("a")), "2.0 GB", .get)
        says(standing(build("a", state: "waiting")), "Waits for the other download", .stop)
        says(standing(build("a", state: "downloading")), "1.2 of 2.0 GB, soon done", .stop)
        says(standing(build("a", state: "checking")), "Checking the files", nil)
        says(standing(build("a", state: "stopped")), "Stopped at 1.2 of 2.0 GB. It goes on from there.", .get)
        says(standing(build("a", state: "failed", error: "Lost.")), "Lost.", .retry)
        says(standing(build("a", state: "failed", lack: "space", error: "Lost.")), "Lacks space.", .clean)
        says(standing(build("a", lack: "memory")), "Lacks memory.", nil)
        says(standing(build("a", lack: "vocula")), "Lacks vocula.", .upgrade)
        says(standing(build("a"), online: false), "You are offline. Models on this Mac still work.", nil)
        says(standing(build("a", state: "ready", installed: true)), "2.0 GB", .open)
        says(standing(build("a", state: "ready", installed: true), arrived: true), "Ready", .hear)
        let two = [voice("Me", "a"), voice("Mai"), voice("Ba", "a")]
        says(standing(build("a", state: "ready", installed: true), two), "2.0 GB. Speaks for Me and Ba", nil)
        let old = build("a", state: "ready", installed: true, newest: false)
        says(standing(old, two), "A newer version, 1.0 GB. Yours works until you change.", .update)
        says(standing(old, two, online: false), "2.0 GB. Speaks for Me and Ba", nil)
        says(standing(old, of: model("m", [old], withdrawn: "Its licence changed.")),
            "No longer offered. Its licence changed. Your copy still works.", .remove)
        says(standing(build("a"), of: model("m", [build("a")], commercial: "new")), "2.0 GB. For your own use only", .get)
        let mai = [voice("Mai", speaks: "vi")]
        says(standing(build("a"), mai), "2.0 GB. Does not speak vi, which Mai uses", .get)
        says(standing(build("a"), mai, sized: false), "Does not speak vi, which Mai uses", .get)
        says(standing(build("a"), sized: false), "", .get)
    }

    func testAVoiceWithoutAModelOfItsOwnUsesTheDefault() {
        let all = Catalogue(
            free: 0, models: [model("m", [build("big", standard: true), build("new", lack: "vocula"), build("small")])], downloads: [])
        XCTAssertEqual(all.speaker(for: voice("Me"))?.id, "big")
        XCTAssertEqual(all.speaker(for: voice("Me", "small"))?.id, "small")
        for gone in ["withdrawn", "new"] { XCTAssertEqual(all.speaker(for: voice("Me", gone))?.id, "big") }
    }

    func testARowIsAboutTheBuildThatMatters() {
        func shown(_ builds: [Build], _ voices: [Voice] = []) -> String {
            Catalogue(free: 0, models: [], downloads: []).shown(model("m", builds), voices).id
        }
        let plain = build("plain"), standard = build("standard", standard: true), here = build("here", installed: true)
        XCTAssertEqual(shown([plain, build("other")]), "plain")
        XCTAssertEqual(shown([plain, standard]), "standard")
        XCTAssertEqual(shown([plain, standard, here]), "here")
        XCTAssertEqual(shown([plain, standard, here, build("busy", state: "waiting")]), "busy")
        let all = Catalogue(free: 0, models: [model("m", [here, build("mine", installed: true)])], downloads: [])
        XCTAssertEqual(all.shown(all.models[0], [voice("Me", "mine")]).id, "mine")
    }

    func testTheListIsSortedAndFiltered() {
        let all = [
            model("B", [build("b", gb: 3, likeness: ["en": 0.7, "vi": 0.9])], languages: ["en", "vi"], released: "2026-04-03", downloads: 5),
            model("A", [build("a", gb: 2.5)], released: "2026-01-21", downloads: 9),
            model("C", [build("c", gb: 4), build("d", gb: 0.9, likeness: ["en": 0.8])], released: "2026-05-01", commercial: "no"),
        ]
        func names(_ change: (inout Shelf) -> Void) -> String {
            var shelf = Shelf()
            change(&shelf)
            return shelf.sorted(all.filter(shelf.shows)).map(\.name).joined()
        }
        XCTAssertEqual(names { _ in }, "ABC")
        XCTAssertEqual(names { $0.order = .newest }, "CBA")
        XCTAssertEqual(names { $0.order = .smallest }, "CAB")
        XCTAssertEqual(names { $0.order = .measured }, "CBA")  // A has no number, and comes last.
        XCTAssertEqual(names { $0.language = "vi" }, "B")
        XCTAssertEqual(names { $0.largest = 1 }, "C")
        XCTAssertEqual(names { $0.commercial = true }, "AB")
        XCTAssertEqual(names { $0.measured = true }, "BC")
        let strict = Shelf(language: "km", largest: 1)
        XCTAssertEqual(strict.nothing { _ in "Khmer" }, "No model speaks Khmer and is under 1 GB")
    }

    func testTheCleanUpTicksOnlyWhatNobodyMisses() {
        func row(_ model: String, _ kind: String = "model", listens: Bool = false, frees: Double = 1e9, shared: Bool = false) -> Stored {
            Stored(model: model, kind: kind, name: model, listens: listens, bytes: 2e9, frees: frees, shared: shared, used: 0)
        }
        let all = Catalogue(
            free: 0,
            models: [model("m", [
                build("spare", installed: true), build("standard", installed: true, standard: true), build("mine", installed: true),
            ])],
            downloads: [
                row("mine"), row("standard"), row("spare"), row("words", listens: true), row("half", "unfinished"),
                row("mine", "old"), row("theirs", frees: 5, shared: true),
            ])
        let voices = [voice("Me", "mine"), voice("Mai")]
        let ticked = all.unneeded(voices)
        XCTAssertEqual(ticked, ["spare model", "half unfinished", "mine old"])
        XCTAssertEqual(all.freed(ticked), 3e9)
        XCTAssertEqual(all.unneeded([]), ["half unfinished", "mine old"])  // Their first voice may need it.

        func says(_ row: Int, _ ticked: Set<String>) -> String {
            all.purpose(of: all.downloads[row], ticked: ticked, voices: voices, now: Date(timeIntervalSince1970: 6 * 86400))
        }
        XCTAssertEqual(says(0, []), "Speaks for Me")
        XCTAssertEqual(says(0, ["mine model"]), "Me will use standard instead")
        XCTAssertEqual(says(0, ["mine model", "standard model"]), "Me will use spare instead")
        XCTAssertEqual(says(0, ["mine model", "standard model", "spare model"]), "You cannot speak in your voice until you get one again")
        XCTAssertEqual(says(2, []), "No voice uses it. Last used 6 days ago")
        XCTAssertTrue(says(6, []).hasSuffix("Other apps may use it, so this frees 0.0 GB of 2.0 GB"))
    }

    func testARowThatCannotBeRemovedStaysTicked() {
        func row(_ model: String, _ kind: String) -> Stored {
            Stored(model: model, kind: kind, name: model, listens: false, bytes: 1, frees: 1, shared: false)
        }
        // "m" lost one of its files, so what is left of it is an unfinished download now.
        let all = Catalogue(free: 0, models: [], downloads: [row("m", "unfinished"), row("n", "old"), row("n", "model")])
        XCTAssertEqual(all.left(of: ["m model", "n old", "o old"]) { _ in true }, ["m unfinished", "n old"])
        XCTAssertEqual(all.left(of: ["m model", "n old"]) { $0 == "n" }, ["n old"])
    }

    func testNumbersOfOthersSayWhoseTheyAre() {
        let found = Listing.Report(metric: "likeness", language: "en", value: 72.7, by: "Open TTS Leaderboard", who: "others")
        XCTAssertEqual(found.said { $0 }?.title, "Likeness, en")
        XCTAssertEqual(found.said { $0 }?.value, "72.7 of 100")
        XCTAssertEqual(found.source, "From the Open TTS Leaderboard.")
        XCTAssertEqual(Listing.Report(metric: "x", language: "en", value: 1, by: "Me", who: "maker").source, "Says its maker.")
    }

    func testTheEnginesAnswerIsRead() throws {
        let answer = """
            {"free": 41000000000, "methods": {"likeness-1": {"what": "a", "same_person": [0.65, 0.86]}}, "models": [{
            "id": "m", "name": "M", "maker": "X", "released": "2026-04-03", "status": "offered", "summary": "S", "kind": "voice",
            "good_for": ["a"], "not_good_for": [], "languages": ["en"], "licence": {"id": "MIT", "commercial": "yes", "source": "x/y"},
            "popularity": null, "builds": [{"id": "m", "label": "Full", "bytes": 5, "state": "missing", "installed": false,
            "newest": false, "left": 5, "done": 0, "lack": {"what": "space", "text": "t"}, "default": true, "memory_gb": {"mac": 16, "from": "a"},
            "runtime": "mlx", "measured": [{"metric": "speed", "method": "speed-1", "language": "en", "from": 1.5, "to": 2,
            "device": "Apple M2, 16 GB", "vocula": "0.1.1", "date": "2027-01-02"}]}]}], "downloads": []}
            """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let found = try decoder.decode(Catalogue.self, from: Data(answer.utf8))
        XCTAssertEqual(found.methods["likeness-1"]?.samePerson, [0.65, 0.86])
        XCTAssertEqual(found.builds[0].memoryGb?.mac, 16)
        let speed = found.builds[0].measured[0]
        XCTAssertEqual(speed.said { $0 }, "15 to 20 s")
        XCTAssertEqual(speed.source { $0 }, "January 2027, on Apple M2, 16 GB.")
    }
}

@MainActor
final class ModelTests: XCTestCase {
    private func take(language: String, transcript: String) -> Take {
        Take(id: "t", transcript: transcript, language: language, path: "/tmp/t.wav",
             quality: Quality(seconds: 3, issue: nil))
    }

    func testRedoKeepsItsLineAndAPickedLanguageStartsOver() {
        let model = AppModel()
        model.redo(take(language: "vi", transcript: Lines.passages("vi")[2]))
        XCTAssertEqual(model.language, "vi")
        XCTAssertEqual(model.lineIndex, 2)
        model.choose(language: "en")
        XCTAssertEqual(model.lineIndex, 0)
    }

    func testALanguageChangeKeepsATakeWaitingForItsWords() {
        let model = AppModel()
        model.pending = Pending(voice: "v", name: "V", wav: Data(), text: "hello", language: "en", replaces: nil)
        model.choose(language: "vi")
        XCTAssertEqual(model.pending?.text, "hello")
        model.choose(language: "en")
    }

    func testRedoRefusesALanguageTheModelCannotSpeak() {
        let model = AppModel()
        model.selection = "v"
        model.choose(language: "auto")  // Free speech would take a replacement in any language.
        model.redo(take(language: "fr", transcript: "Bonjour"))  // No models: English and Vietnamese.
        XCTAssertNil(model.recorderFor)
        model.choose(language: "en")
    }

    func testEachVoiceSpeaksWithItsOwnModel() {
        func voice(_ id: String, _ model: String?) -> Voice {
            Voice(id: id, name: id, takes: [], cleanSeconds: 0, ready: true, reference: [:], model: model)
        }
        func speaker(_ id: String, styles: Bool, standard: Bool) -> Model {
            Model(id: id, label: id, languages: "", codes: ["en"], styles: styles, default: standard)
        }
        let model = AppModel()
        model.models = [speaker("plain", styles: false, standard: false), speaker("standard", styles: true, standard: true)]
        model.voices = [voice("new", nil), voice("own", "plain"), voice("gone", "withdrawn")]
        model.selection = "new"
        XCTAssertEqual(model.selectedModel?.id, "standard")
        model.style = "Calm"
        model.selection = "own"
        XCTAssertEqual(model.selectedModel?.id, "plain")
        XCTAssertEqual(model.style, "")  // This model would refuse it.
        XCTAssertFalse(model.modelGone)
        model.selection = "gone"
        XCTAssertEqual(model.selectedModel?.id, "standard")
        XCTAssertTrue(model.modelGone)
    }

    /// A phone that kept its style would have every clip refused.
    func testAStyleGoesWhenTheMacGivesTheVoiceAModelWithoutStyles() {
        func speaker(_ id: String, styles: Bool) -> Model {
            Model(id: id, label: id, languages: "", codes: ["en"], styles: styles, default: styles)
        }
        let models = [speaker("standard", styles: true), speaker("plain", styles: false)]
        let model = AppModel()
        model.voices = [Voice(id: "v", name: "V", takes: [], cleanSeconds: 0, ready: true, reference: [:])]
        model.selection = "v"
        model.learn(models)
        model.style = "Calm"
        model.voices = [Voice(id: "v", name: "V", takes: [], cleanSeconds: 0, ready: true, reference: [:], model: "plain")]
        model.learn(models)
        XCTAssertEqual(model.style, "")
    }

    func testHeardWordsLightUpInOrder() {
        let model = AppModel()
        model.heard = "the quiet river"
        XCTAssertEqual(model.wordsHeard, 3)
    }
}

@MainActor
final class LinesTests: XCTestCase {
    /// One reading should be enough for the best voice, and not so long that the reference clip drowns in it.
    func testEveryPassageIsReadInOneGoAndHeardToItsEnd() {
        for language in Lines.all.keys {
            XCTAssertGreaterThanOrEqual(Lines.passages(language).count, 3, language)
            for passage in Lines.passages(language) { XCTAssertTrue(Lines.has(passage, in: language)) }
        }
        let model = AppModel()
        for language in ["en", "vi"] {  // What the app offers before it knows more.
            model.choose(language: language)
            for index in model.lines.indices {
                model.lineIndex = index
                model.heard = model.line
                XCTAssertEqual(model.wordsHeard, AppModel.words(model.line).count, model.line)
            }
        }
        for passage in Lines.passages("en") { XCTAssertTrue((30...42).contains(passage.split(separator: " ").count), passage) }
        model.choose(language: "en")
    }
}

/// Without a Mac the recordings on the iPhone are the only copy.
@MainActor
final class StandaloneTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vocula-standalone-test")
    private let wav = wavData([Int16](repeating: 0, count: 24000), rate: 24000)

    override func setUp() { try? FileManager.default.removeItem(at: folder) }

    func testRecordingsSurviveARelaunchInAMovedFolder() throws {
        let store = Standalone(folder: folder)
        XCTAssertEqual(try store.voices().count, 0)
        let voice = try store.createVoice(name: "Mine")
        _ = try store.addTake(voice: voice.id, wav: wav, transcript: "Bonjour", language: "fr")

        // iOS gives the app's folder a new path when the app is updated.
        let moved = folder.deletingLastPathComponent().appendingPathComponent("vocula-standalone-moved")
        try? FileManager.default.removeItem(at: moved)
        try FileManager.default.moveItem(at: folder, to: moved)
        let take = try XCTUnwrap(Standalone(folder: moved).voices().first?.takes.first)
        XCTAssertEqual(take.transcript, "Bonjour")
        XCTAssertEqual(take.language, "fr")
        XCTAssertEqual(take.quality.seconds, 1, accuracy: 0.01)
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: take.path)), wav)
    }

    func testAListThatCannotBeReadIsNotSavedOver() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let list = folder.appendingPathComponent("voices.json")
        try Data("broken".utf8).write(to: list)
        let store = Standalone(folder: folder)
        XCTAssertThrowsError(try store.createVoice(name: "Mine"))
        XCTAssertEqual(try Data(contentsOf: list), Data("broken".utf8))
    }

    /// Unpairing, or a Mac that goes away, must not cost a recording the Mac does not have yet.
    func testTakesTheMacDoesNotHaveAreKeptUnderTheirVoice() throws {
        let model = AppModel()
        model.unsent = [PendingTake(
            voice: "duyet-1a2b3c", name: "Duyet", wav: wav, transcript: "One", language: "en", replaces: nil)]
        model.pending = Pending(voice: "duyet-1a2b3c", name: "Duyet", wav: wav, text: " ", language: "vi", replaces: nil)
        try model.keepTakes(in: Standalone(folder: folder))

        let voices = try Standalone(folder: folder).voices()
        XCTAssertEqual(voices.map(\.id), ["duyet-1a2b3c"])  // The Mac's own id, to go back to that voice.
        XCTAssertEqual(voices.first?.name, "Duyet")
        XCTAssertEqual(voices.first?.takes.map(\.transcript), ["One", ""])
        XCTAssertEqual(voices.first?.takes.map(\.language), ["en", "vi"])
        XCTAssertTrue(model.unsent.isEmpty)
        XCTAssertNil(model.pending)
    }

    func testATakeThatCannotBeKeptStaysInTheApp() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("broken".utf8).write(to: folder.appendingPathComponent("voices.json"))
        let model = AppModel()
        model.pending = Pending(voice: "v", name: "V", wav: wav, text: "One", language: "en", replaces: nil)
        XCTAssertThrowsError(try model.keepTakes(in: Standalone(folder: folder)))
        XCTAssertEqual(model.unsent.map(\.transcript), ["One"])
    }

    func testDeletingATakeRemovesItsFileOnly() throws {
        let store = Standalone(folder: folder)
        let voice = try store.createVoice(name: "Mine")
        _ = try store.addTake(voice: voice.id, wav: wav, transcript: "One", language: "en")
        let both = try store.addTake(voice: voice.id, wav: wav, transcript: "Two", language: "en").takes
        let left = try store.deleteTake(voice: voice.id, take: both[0].id).takes
        XCTAssertEqual(left.map(\.transcript), ["Two"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: both[0].path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: both[1].path))
    }

    func testTextIsSplitIntoSentences() {
        XCTAssertEqual(Standalone.sentences("One. Two! Three?").count, 3)
    }

    func testTheBuiltInVoiceSpeaksTheLanguageAsked() {
        XCTAssertEqual(BuiltInVoice.voice("en")?.language.hasPrefix("en"), true)
        XCTAssertTrue(BuiltInVoice.languages.contains("en"))
    }

    /// The app lights up words by these times, so they must run through the whole clip.
    func testTheBuiltInVoiceTellsWhenEachWordStarts() async throws {
        let text = "The quiet river runs past nine old houses before it reaches the sea."
        var events: [SpeechEvent] = []
        try await Standalone(folder: folder).speak(text: text, language: "en", job: "marks") { events.append($0) }
        let audio = try XCTUnwrap(events.first { $0.event == "audio" })
        let seconds = try XCTUnwrap(events.last?.duration)
        let marks = audio.marks ?? []
        print("MARKS \(seconds) s:", marks.map { String(format: "%.2f@%d", $0.start, $0.from) }.joined(separator: " "))
        XCTAssertGreaterThanOrEqual(marks.count, 12)
        XCTAssertEqual(marks.map(\.start), marks.map(\.start).sorted())
        XCTAssertEqual(marks.map(\.from), marks.map(\.from).sorted())
        XCTAssertLessThan(try XCTUnwrap(marks.first?.start), 1)
        XCTAssertGreaterThan(try XCTUnwrap(marks.last?.start), seconds / 2)
        XCTAssertLessThan(try XCTUnwrap(marks.last?.start), seconds)
    }

    func testTextWithNothingToSayEndsAtOnce() async {
        let began = Date()
        try? await Standalone(folder: folder).speak(text: "…", language: "en", job: "nothing") { _ in }
        XCTAssertLessThan(Date().timeIntervalSince(began), 5)
    }
}

/// The limit decides who is asked to pay, so it must neither skip a day nor carry one over.
final class FreeClipsTests: XCTestCase {
    func testClipsRunOutAndComeBackTheNextDay() throws {
        let clips = FreeClips(defaults: try XCTUnwrap(UserDefaults(suiteName: "vocula-free-clips-test")))
        clips.forget()
        defer { clips.forget() }
        let evening = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 2, hour: 23, minute: 59)))
        XCTAssertEqual(clips.left(on: evening), FreeClips.daily)
        for _ in 0...FreeClips.daily { clips.spend(on: evening) }
        XCTAssertEqual(clips.left(on: evening), 0)
        XCTAssertEqual(clips.left(on: evening.addingTimeInterval(120)), FreeClips.daily)
    }
}

final class OwnedTests: XCTestCase {
    func testAPurchaseHoldsUntilTheAppStoreListsIt() {
        var owned = Owned()
        let before = owned.ask()
        owned.buy("lifetime")
        owned.answer([], to: before)
        owned.answer([], to: owned.ask())
        XCTAssertEqual(owned.ids, ["lifetime"])
        owned.answer(["lifetime"], to: owned.ask())
        owned.answer([], to: owned.ask())  // Listed once, so from now on the App Store decides.
        XCTAssertEqual(owned.ids, [])
    }

    func testAnOlderAnswerUndoesNothingNewer() {
        var owned = Owned()
        XCTAssertNil(owned.ids)
        let older = owned.ask(), newer = owned.ask()
        owned.answer(["weekly"], to: newer)
        owned.answer([], to: older)
        XCTAssertEqual(owned.ids, ["weekly"])
    }

    func testAnAnswerCountsWhileANewerQuestionIsOpen() {
        var owned = Owned()
        let first = owned.ask()
        _ = owned.ask()
        owned.answer(["lifetime"], to: first)
        XCTAssertEqual(owned.ids, ["lifetime"])
    }

    func testARefundIsNotKept() {
        var owned = Owned()
        owned.buy("lifetime")
        owned.refund("lifetime")
        owned.answer([], to: owned.ask())
        XCTAssertEqual(owned.ids, [])
    }
}

final class ClipStoreTests: XCTestCase {
    /// A clip of another day plays sentence by sentence, with the same words lit, and the effect it had.
    func testAClipComesBackAsItWas() throws {
        let store = ClipStore(folder: FileManager.default.temporaryDirectory.appendingPathComponent("vocula-clips-test"))
        store.deleteAll()
        defer { store.deleteAll() }
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 22050, channels: 1))
        let clips = try [4410, 8820].map { frames in
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)))
            buffer.frameLength = AVAudioFrameCount(frames)
            return buffer
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("vocula-whole-test.wav")
        try writeAudio(clips, to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        var turn = Turn(voiceID: "a", voiceName: "Mine", text: "One. Two.")
        turn.sentences = ["One.", "Two."]
        turn.marks = [[Mark(start: 0, from: 0, to: 3)], []]
        turn.clips = clips
        turn.file = file
        turn.duration = 0.6
        turn.file = try store.keep(turn)
        turn.effect = .cave
        _ = try store.keep(turn)

        let back = try XCTUnwrap(store.turns().first)
        XCTAssertEqual(back.id, turn.id)
        XCTAssertEqual(back.text, turn.text)
        XCTAssertEqual(back.marks, turn.marks)
        XCTAssertEqual(back.effect, .cave)
        XCTAssertEqual(try store.sounds(of: back).map(\.frameLength), [4410, 8820])
        XCTAssertEqual(try Player.load(XCTUnwrap(back.file)).frameLength, 13230)

        store.delete(turn.id)
        XCTAssert(store.turns().isEmpty)

        // One that was stopped has no file yet, and is kept as far as it went.
        var stopped = Turn(voiceID: "a", voiceName: "Mine", text: "One. Two. Three.")
        stopped.sentences = turn.sentences
        stopped.clips = clips
        XCTAssertEqual(try Player.load(store.keep(stopped)).frameLength, 13230)
    }
}

final class TimeLeftTests: XCTestCase {
    func testTellsOnlyWhatItKnows() {
        XCTAssertEqual(timeLeft(from: 0, to: 0.1, of: 3, in: 2), "")  // Too early to tell.
        XCTAssertEqual(timeLeft(from: 1, to: 1, of: 3, in: 60), "")
        // Half of what was left at the start took a minute; what was there before does not count.
        XCTAssertEqual(timeLeft(from: 1, to: 2, of: 3, in: 120), "about 2 minutes left")
        XCTAssertEqual(timeLeft(from: 0, to: 2.9, of: 3, in: 120), "less than a minute left")
    }
}

final class ReadingTests: XCTestCase {
    private let text = "Hi there.  How are you?"
    private let sentences = ["Hi there.", "How are you?"]
    private let marks = [[Mark(start: 0.1, from: 0, to: 2), Mark(start: 0.5, from: 3, to: 8)], []]

    private func now(_ sentence: Int, _ elapsed: Double, in text: String? = nil) throws -> String {
        let reading = try XCTUnwrap(Reading(
            text: text ?? self.text, sentences: sentences, marks: marks, sentence: sentence, elapsed: elapsed))
        return String(reading.text[reading.now])
    }

    func testTheWordBeingSaidIsLit() throws {
        XCTAssertEqual(try now(0, 0), "")
        XCTAssertEqual(try now(0, 0.2), "Hi")
        XCTAssertEqual(try now(0, 2), "there")
    }

    func testASentenceWithoutTimesIsLitWhole() throws {
        XCTAssertEqual(try now(1, 0), "How are you?")
        XCTAssertEqual(try now(1, 0, in: "Words the engine changed"), "How are you?")
    }

    func testTimesCountInUTF16() throws {
        let text = "👍 được rồi"
        let reading = try XCTUnwrap(Reading(
            text: text, sentences: [text], marks: [[Mark(start: 0, from: 3, to: 7)]], sentence: 0, elapsed: 1))
        XCTAssertEqual(String(text[reading.now]), "được")
    }
}

/// Motion is worked out again on every frame, at 120 a second, so it must stay in bounds and be cheap.
final class MotionTests: XCTestCase {
    func testTheDropStaysInOnePieceAndSettles() {
        let drop = Drop()
        for frame in 0..<1200 { drop.step(1.0 / 120, level: frame / 20 % 2 == 0 ? 1 : 0) }
        XCTAssertLessThan(drop.edge.map(abs).max()!, 0.5)
        XCTAssertLessThan(abs(drop.radius - 1), 0.3)
        for _ in 0..<1200 { drop.step(1.0 / 120, level: 0) }
        XCTAssertLessThan(drop.edge.map(abs).max()!, 0.03)
        XCTAssertEqual(drop.radius, 1, accuracy: 0.01)
    }

    func testTheSecondForkAnswersAfterTheFirst() {
        let forks = Forks()
        forks.strike()
        forks.step(0.1)
        XCTAssertGreaterThan(forks.swing, 0.5)
        XCTAssertEqual(forks.answer, 0)  // The sound has not reached it yet.
        var answer = 0.0
        for _ in 0..<240 {
            forks.step(1.0 / 120)
            answer = max(answer, abs(forks.answer))
        }
        XCTAssertGreaterThan(answer, 0.2)
        for _ in 0..<1200 { forks.step(1.0 / 120) }
        XCTAssertLessThan(forks.swing, 0.004)
    }

    func testAFrameCostsLittle() {
        let drop = Drop(), forks = Forks(), frames = 12000
        forks.strike()
        let taken = ContinuousClock().measure {
            for frame in 0..<frames {
                drop.step(1.0 / 120, level: Double(frame % 40) / 40)
                forks.step(1.0 / 120)
            }
        }
        let each = Double(taken.components.attoseconds) / 1e18 + Double(taken.components.seconds)
        print("MOTION \(each / Double(frames) * 1e6) µs a frame, of 8333")
        XCTAssertLessThan(each / Double(frames), 0.0008)  // A tenth of a frame, even in this debug build.
    }
}

final class VoicePageTests: XCTestCase {
    /// The voice was last recorded at second 1000 and speaks with model "m".
    private func made(
        _ text: String, voice: String = "mine", plain: Bool = true, at: Double = 2000, model: String? = "m",
        takes: [String]? = ["a", "b"]
    ) -> VoicePage.Made {
        VoicePage.Made(
            id: UUID(), voice: voice, text: text, plain: plain, made: Date(timeIntervalSince1970: at), model: model,
            takes: takes)
    }

    private func kept(
        _ lines: [String], model: String? = "m", recorded: Double? = 1000, takes: [String] = ["a", "b"],
        _ clips: [VoicePage.Made]
    ) -> [UUID?] {
        VoicePage.sentences(lines, voice: "mine", model: model, recorded: recorded, takes: takes, made: clips).map(\.kept)
    }

    /// A recording that was deleted lowers the newest date, so a clip made from it would look new.
    func testAClipMadeFromADeletedRecordingIsNotKept() {
        let clip = made("One.")
        XCTAssertEqual(kept(["One."], takes: ["a"], [clip]), [nil], "A recording is gone")
        XCTAssertEqual(kept(["One."], takes: ["a", "b", "c"], [clip]), [nil], "A recording was added")
        XCTAssertEqual(kept(["One."], takes: ["b", "a"], [clip]), [clip.id], "The same recordings")
        XCTAssertEqual(kept(["One."], [made("One.", takes: nil)]), [nil], "Unknown is never the same")
    }

    /// A clip that was stopped after its first sentences is not the whole sentence.
    func testOnlyAWholeClipIsPlain() {
        func plain(stopped: Bool = false, effect: Bool = false, failed: Bool = false, sound: Bool = true) -> Bool {
            VoicePage.plain(finished: true, sound: sound, failed: failed, effect: effect, stopped: stopped)
        }
        XCTAssertTrue(plain())
        XCTAssertFalse(plain(stopped: true))
        XCTAssertFalse(plain(effect: true))
        XCTAssertFalse(plain(failed: true))
        XCTAssertFalse(plain(sound: false))
        XCTAssertFalse(VoicePage.plain(finished: false, sound: true, failed: false, effect: false, stopped: false))
    }

    /// The picks of a voice go when the voice is gone, for a list of voices that is known.
    func testPicksOfAVoiceThatIsGoneAreForgotten() {
        let picks = ["a": ["m": 2], "b": ["n": 1]]
        XCTAssertEqual(VoicePage.kept(picks, among: ["a"]), ["a": ["m": 2]])
        XCTAssertEqual(VoicePage.kept(picks, among: ["a", "b", "c"]), picks)
    }

    /// A sentence already said is played again. It is not made again, as every clip counts toward the free ones.
    func testASentenceAlreadyMadeIsKept() {
        let old = made("Good morning."), new = made(" Good morning.\n")
        XCTAssertEqual(kept(["Good morning.", "Hello."], [old, new]), [new.id, nil], "The newest clip of the sentence is kept, and a new one is made otherwise")
    }

    /// A clip by another voice, or with an effect, is not this voice as it sounds.
    func testOnlyThisVoicesPlainClipsStandIn() {
        XCTAssertEqual(kept(["One.", "Two."], [made("One.", voice: "other"), made("Two.", plain: false)]), [nil, nil])
    }

    /// A clip from before the voice got a new recording does not sound like it any more.
    func testAClipFromBeforeANewRecordingIsNotKept() {
        XCTAssertEqual(kept(["One."], [made("One.", at: 999)]), [nil], "Made before the newest recording")
        XCTAssertEqual(kept(["One."], [made("One.", at: 1000.5)]), [nil], "Made in the second of the recording")
        let after = made("One.", at: 1001)
        XCTAssertEqual(kept(["One."], [after]), [after.id], "Made after it")
        XCTAssertEqual(kept(["One."], recorded: 1500, [after]), [nil], "A newer recording makes it old")
    }

    /// A clip by another model, or by one nobody knows, is not the voice as it is chosen now.
    func testAClipByAnotherModelIsNotKept() {
        XCTAssertEqual(kept(["One."], [made("One.", model: "n")]), [nil])
        XCTAssertEqual(kept(["One."], [made("One.", model: nil)]), [nil])
        XCTAssertEqual(kept(["One."], model: "n", [made("One.")]), [nil], "The voice changed its model")
        XCTAssertEqual(kept(["One."], model: nil, [made("One.", model: nil)]), [nil], "Unknown is never the same")
        XCTAssertEqual(kept(["One."], recorded: nil, [made("One.")]), [nil], "A voice with no known recording date")
        let older = made("One.", at: 3000, model: "n"), newer = made("One.", at: 2000)
        XCTAssertEqual(kept(["One."], [newer, older]), [newer.id], "An older good clip stands in when the newest is of another model")
    }

    func testOnlyTheFirstFewSentencesAreOffered() {
        XCTAssertEqual(kept(["a", "b", "c"], []).count, 2)
        XCTAssertEqual(kept(["a"], []).count, 1)
    }

    func testTheNewestRecordingsComeFirstAndThoseWithAProblemLast() {
        let all = [("a", false), ("b", true), ("c", false), ("d", false)].map { VoicePage.Recording(id: $0.0, problem: $0.1) }
        XCTAssertEqual(VoicePage.recordings(all), ["d", "c"])
        XCTAssertEqual(VoicePage.recordings(all, limit: 4), ["d", "c", "a", "b"])
        XCTAssertEqual(VoicePage.recordings([]), [])
    }
}
