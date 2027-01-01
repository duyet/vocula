import AVFoundation
import NaturalLanguage

/// Stands in for the Mac so the iPhone app works on its own: the system voice speaks, and
/// practice takes stay on this device. Nothing is cloned and nothing leaves the device.
@MainActor
final class Demo {
    private var all = [Demo.voice(id: "demo", name: "Demo voice", takes: [])]
    private static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vocula-demo")
    private var folder: URL { Self.folder }
    private let synthesizer = AVSpeechSynthesizer()
    private var cancelled: Set<String> = []

    private static func voice(id: String, name: String, takes: [Take]) -> Voice {
        // Ready from the start: the system voice needs no takes.
        Voice(
            id: id, name: name, takes: takes, cleanSeconds: takes.reduce(0) { $0 + $1.quality.seconds },
            ready: true, reference: [:])
    }

    /// Remove the recordings and clips of any earlier demo.
    static func clear() { try? FileManager.default.removeItem(at: folder) }

    func voices() -> [Voice] { all }

    func createVoice(name: String) -> Voice {
        let voice = Self.voice(id: UUID().uuidString, name: name, takes: [])
        all.append(voice)
        return voice
    }

    func deleteVoice(_ id: String) {
        all.first { $0.id == id }?.takes.forEach { try? FileManager.default.removeItem(atPath: $0.path) }
        all.removeAll { $0.id == id }
    }

    func addTake(voice id: String, wav: Data, transcript: String) throws -> Voice {
        guard let index = all.firstIndex(where: { $0.id == id }) else { throw EngineError("No such voice.") }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let take = UUID().uuidString
        let file = folder.appendingPathComponent("\(take).wav")
        try wav.write(to: file)
        let audio = try AVAudioFile(forReading: file)
        let seconds = Double(audio.length) / audio.processingFormat.sampleRate
        let added = Take(
            id: take, transcript: transcript, language: Self.language(transcript), path: file.path,
            quality: Quality(seconds: seconds, score: 0, issue: nil))
        all[index] = Self.voice(id: id, name: all[index].name, takes: all[index].takes + [added])
        return all[index]
    }

    func deleteTake(voice id: String, take: String) throws -> Voice {
        guard let index = all.firstIndex(where: { $0.id == id }) else { throw EngineError("No such voice.") }
        all[index].takes.filter { $0.id == take }.forEach { try? FileManager.default.removeItem(atPath: $0.path) }
        all[index] = Self.voice(id: id, name: all[index].name, takes: all[index].takes.filter { $0.id != take })
        return all[index]
    }

    func setWords(voice id: String, take: String, words: String) throws -> Voice {
        guard let index = all.firstIndex(where: { $0.id == id }) else { throw EngineError("No such voice.") }
        let takes = all[index].takes.map {
            $0.id != take ? $0 : Take(
                id: $0.id, transcript: words, language: Self.language(words), path: $0.path, quality: $0.quality)
        }
        all[index] = Self.voice(id: id, name: all[index].name, takes: takes)
        return all[index]
    }

    func cancel(job: String) { cancelled.insert(job) }

    static func language(_ text: String) -> String {
        NLLanguageRecognizer.dominantLanguage(for: text) == .vietnamese ? "vi" : "en"
    }

    static func sentences(_ text: String) -> [String] {
        var found: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { sentence, _, _, _ in
            let trimmed = (sentence ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { found.append(trimmed) }
        }
        return found
    }

    /// The same events the Mac sends: one "audio" per sentence, then "done" with the whole clip.
    func speak(text: String, job: String, onEvent: @MainActor (SpeechEvent) async throws -> Void) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let sentences = Self.sentences(text)
        let voice = AVSpeechSynthesisVoice(language: Self.language(text) == "vi" ? "vi-VN" : "en-US")
        var all: [AVAudioPCMBuffer] = []
        var index = 0
        for sentence in sentences {
            if cancelled.contains(job) { throw CancellationError() }
            let buffers = try await synthesize(sentence, voice: voice)
            if buffers.isEmpty { continue }  // Nothing the voice can say, such as punctuation only.
            let file = folder.appendingPathComponent("\(job)-\(index).wav")
            try write(buffers, to: file)
            all += buffers
            try await onEvent(SpeechEvent(
                event: "audio", index: index, total: sentences.count, text: sentence, path: file.path,
                duration: nil, error: nil))
            index += 1
        }
        let whole = folder.appendingPathComponent("\(job).wav")
        try write(all, to: whole)
        let frames = all.reduce(0) { $0 + Double($1.frameLength) }
        try await onEvent(SpeechEvent(
            event: "done", index: nil, total: nil, text: nil, path: whole.path,
            duration: frames / (all.first?.format.sampleRate ?? 1), error: nil))
    }

    private func synthesize(_ text: String, voice: AVSpeechSynthesisVoice?) async throws -> [AVAudioPCMBuffer] {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        let collected = Collected()
        synthesizer.write(utterance) { buffer in
            guard let buffer = buffer as? AVAudioPCMBuffer else { return }
            collected.add(buffer)
        }
        // An empty buffer marks the end. Give up if the system voice never sends one.
        for _ in 0..<600 {
            let (buffers, finished) = collected.state
            if finished { return buffers }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw EngineError("The system voice is not available on this device.")
    }

    private func write(_ buffers: [AVAudioPCMBuffer], to url: URL) throws {
        guard let format = buffers.first?.format else { throw EngineError("There is nothing to speak.") }
        try? FileManager.default.removeItem(at: url)
        // Released when this function returns, which finishes the file.
        let file = try AVAudioFile(
            forWriting: url, settings: format.settings, commonFormat: format.commonFormat,
            interleaved: format.isInterleaved)
        for buffer in buffers { try file.write(from: buffer) }
    }

    /// Buffers arrive on the synthesizer's own thread.
    private final class Collected: @unchecked Sendable {
        private let lock = NSLock()
        private var buffers: [AVAudioPCMBuffer] = []
        private var finished = false

        func add(_ buffer: AVAudioPCMBuffer) {
            lock.withLock {
                if buffer.frameLength == 0 { finished = true } else { buffers.append(buffer) }
            }
        }

        var state: ([AVAudioPCMBuffer], Bool) { lock.withLock { (buffers, finished) } }
    }
}
