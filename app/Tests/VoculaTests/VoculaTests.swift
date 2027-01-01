import AVFoundation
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

@MainActor
final class ModelTests: XCTestCase {
    private func take(language: String, transcript: String) -> Take {
        Take(id: "t", transcript: transcript, language: language, path: "/tmp/t.wav",
             quality: Quality(seconds: 3, score: 90, issue: nil))
    }

    func testRedoKeepsItsLineAndAPickedLanguageStartsOver() {
        let model = AppModel()
        model.redo(take(language: "vi", transcript: Lines.all["vi"]![4]))
        XCTAssertEqual(model.language, "vi")
        XCTAssertEqual(model.lineIndex, 4)
        model.choose(language: "en")
        XCTAssertEqual(model.lineIndex, 0)
    }

    func testALanguageChangeKeepsATakeWaitingForItsWords() {
        let model = AppModel()
        model.pending = Pending(voice: "v", wav: Data(), text: "hello", language: "en", replaces: nil)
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

    func testHeardWordsLightUpInOrder() {
        let model = AppModel()
        model.heard = "the quiet river"
        XCTAssertEqual(model.wordsHeard, 3)
    }

    func testDemoKeepsVoicesAndSplitsSentences() {
        let demo = Demo()
        _ = demo.createVoice(name: "Mine")
        XCTAssertEqual(demo.voices().map(\.name), ["Demo voice", "Mine"])
        XCTAssertTrue(demo.voices().allSatisfy(\.ready))
        XCTAssertEqual(Demo.sentences("One. Two! Three?").count, 3)
    }
}
