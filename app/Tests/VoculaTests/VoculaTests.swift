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
            Model(id: id, label: id, languages: "", codes: ["en"], downloadGb: 1, tested: true, styles: styles, default: standard)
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
            Model(id: id, label: id, languages: "", codes: ["en"], downloadGb: 1, tested: true, styles: styles, default: styles)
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
