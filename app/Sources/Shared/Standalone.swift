import AVFoundation
import NaturalLanguage

/// The iPhone app without a Mac: the device's built-in voice speaks, and recorded takes are kept
/// here until they are moved to a Mac. Nothing is cloned and nothing leaves the device.
@MainActor
final class Standalone {
    static let home = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Recordings")
    /// Finished speech. Only needed while it is on screen.
    private static let clips = FileManager.default.temporaryDirectory.appendingPathComponent("vocula-clips")

    /// Holds the takes, and `voices.json`, which lists them.
    private let folder: URL
    private var index: URL { folder.appendingPathComponent("voices.json") }
    private let synthesizer = AVSpeechSynthesizer()
    private var cancelled: Set<String> = []

    init(folder: URL = Standalone.home) { self.folder = folder }

    private static func voice(id: String, name: String, takes: [Take]) -> Voice {
        Voice(
            id: id, name: name, takes: takes, cleanSeconds: takes.reduce(0) { $0 + $1.quality.seconds },
            ready: true, reference: [:])
    }

    /// Remove the speech made for an earlier screen or run. Recordings stay.
    static func clearClips() { try? FileManager.default.removeItem(at: clips) }

    /// A list that cannot be read is an error, never an empty one: saving over it would lose the takes.
    func voices() throws -> [Voice] {
        guard FileManager.default.fileExists(atPath: index.path) else { return [] }
        return try JSONDecoder().decode([Voice].self, from: Data(contentsOf: index)).map { voice in
            // iOS moves the app's folder on an update, so only the file's name still holds.
            Self.voice(id: voice.id, name: voice.name, takes: voice.takes.map {
                copy($0, path: folder.appendingPathComponent(($0.path as NSString).lastPathComponent).path)
            })
        }
    }

    private func copy(_ take: Take, words: String? = nil, path: String? = nil) -> Take {
        Take(
            id: take.id, transcript: words ?? take.transcript, language: take.language, path: path ?? take.path,
            quality: take.quality, source: take.source)
    }

    private func save(_ voices: [Voice]) throws {
        try makeFolder()
        try JSONEncoder().encode(voices).write(to: index, options: .atomic)
    }

    private func makeFolder() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // The app promises that recordings stay on the device, so they are kept out of iCloud backups.
        var folder = self.folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }

    private func change(_ id: String, _ work: ([Take]) -> [Take]) throws -> Voice {
        var all = try voices()
        guard let index = all.firstIndex(where: { $0.id == id }) else { throw EngineError("No such voice.") }
        all[index] = Self.voice(id: id, name: all[index].name, takes: work(all[index].takes))
        try save(all)
        return all[index]
    }

    func createVoice(name: String) throws -> Voice {
        let voice = Self.voice(id: UUID().uuidString, name: name, takes: [])
        try save(try voices() + [voice])
        return voice
    }

    /// Make room for the takes of a voice on a Mac. It keeps the id it has there.
    func hold(voice id: String, name: String) throws {
        let all = try voices()
        if !all.contains(where: { $0.id == id }) { try save(all + [Self.voice(id: id, name: name, takes: [])]) }
    }

    func deleteVoice(_ id: String) throws {
        let all = try voices()
        try save(all.filter { $0.id != id })
        all.first { $0.id == id }?.takes.forEach { try? FileManager.default.removeItem(atPath: $0.path) }
    }

    func addTake(voice id: String, wav: Data, transcript: String, language: String, source: String? = nil) throws -> Voice {
        try makeFolder()
        let take = UUID().uuidString
        let file = folder.appendingPathComponent("\(take).wav")
        try wav.write(to: file, options: .atomic)
        let audio = try AVAudioFile(forReading: file)
        let seconds = Double(audio.length) / audio.processingFormat.sampleRate
        return try change(id) {
            $0 + [Take(
                id: take, transcript: transcript, language: language, path: file.path,
                quality: Quality(seconds: seconds, score: 0, issue: nil), source: source)]
        }
    }

    func deleteTake(voice id: String, take: String) throws -> Voice {
        let old = try voices().flatMap(\.takes).first { $0.id == take }
        let voice = try change(id) { $0.filter { $0.id != take } }
        if let old { try? FileManager.default.removeItem(atPath: old.path) }
        return voice
    }

    func setWords(voice id: String, take: String, words: String) throws -> Voice {
        try change(id) { $0.map { $0.id == take ? copy($0, words: words) : $0 } }
    }

    func cancel(job: String) { cancelled.insert(job) }

    static func sentences(_ text: String) -> [String] {
        var found: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { sentence, _, _, _ in
            let trimmed = (sentence ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { found.append(trimmed) }
        }
        return found
    }

    /// The same events the Mac sends: one "audio" per sentence, then "done" with the whole clip.
    func speak(
        text: String, language: String, job: String, onEvent: @MainActor (SpeechEvent) async throws -> Void
    ) async throws {
        let folder = Self.clips
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let sentences = Self.sentences(text)
        let voice = BuiltInVoice.voice(language)
        var all: [AVAudioPCMBuffer] = []
        var index = 0
        for sentence in sentences {
            if cancelled.contains(job) { throw CancellationError() }
            let (buffers, marks) = try await synthesize(sentence, voice: voice)
            if buffers.isEmpty { continue }  // Nothing the voice can say, such as punctuation only.
            let file = folder.appendingPathComponent("\(job)-\(index).wav")
            try write(buffers, to: file)
            all += buffers
            try await onEvent(SpeechEvent(
                event: "audio", index: index, total: sentences.count, text: sentence, path: file.path,
                duration: nil, error: nil, marks: marks))
            index += 1
        }
        let whole = folder.appendingPathComponent("\(job).wav")
        try write(all, to: whole)
        let frames = all.reduce(0) { $0 + Double($1.frameLength) }
        try await onEvent(SpeechEvent(
            event: "done", index: nil, total: nil, text: nil, path: whole.path,
            duration: frames / (all.first?.format.sampleRate ?? 1), error: nil))
    }

    private func synthesize(_ text: String, voice: AVSpeechSynthesisVoice?) async throws -> ([AVAudioPCMBuffer], [Mark]) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        let collected = Collected()
        synthesizer.delegate = collected  // Held weakly, and `collected` lives until this returns.
        let limit = Task {
            try await Task.sleep(for: .seconds(30))
            collected.finish(EngineError("The built-in voice is not available on this device."))
        }
        defer { limit.cancel() }
        try await withCheckedThrowingContinuation { waiting in
            collected.waiting = waiting
            synthesizer.write(utterance) { buffer in
                if let buffer = buffer as? AVAudioPCMBuffer, buffer.frameLength > 0 { collected.add(buffer) }
            }
        }
        return collected.speech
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

    /// Buffers arrive on the synthesizer's own thread, and the rest on the main one. The times of the
    /// words come only through the delegate: the marker callback of `write` is never called.
    private final class Collected: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
        private let lock = NSLock()
        private var buffers: [AVAudioPCMBuffer] = []
        private var markers: [AVSpeechSynthesisMarker] = []
        /// Set before the synthesizer starts.
        var waiting: CheckedContinuation<Void, Error>?

        func add(_ buffer: AVAudioPCMBuffer) { lock.withLock { buffers.append(buffer) } }

        func finish(_ error: Error? = nil) {
            let waiting = lock.withLock {
                defer { self.waiting = nil }
                return self.waiting
            }
            if let error { waiting?.resume(throwing: error) } else { waiting?.resume() }
        }

        func speechSynthesizer(
            _ synthesizer: AVSpeechSynthesizer, willSpeak marker: AVSpeechSynthesisMarker, utterance: AVSpeechUtterance
        ) {
            if marker.mark == .word { lock.withLock { markers.append(marker) } }
        }

        func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { finish() }
        func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) { finish() }

        /// Each word starts a number of bytes into the sound of the sentence.
        var speech: ([AVAudioPCMBuffer], [Mark]) {
            lock.withLock {
                guard let format = buffers.first?.format else { return ([], []) }
                let second = format.sampleRate * Double(format.streamDescription.pointee.mBytesPerFrame)
                return (buffers, markers.map {
                    Mark(start: Double($0.byteSampleOffset) / second, from: $0.textRange.location, to: $0.textRange.upperBound)
                })
            }
        }
    }
}

/// The voices that come with the device.
enum BuiltInVoice {
    /// The app's codes for the languages they speak.
    static let languages = Array(Set(AVSpeechSynthesisVoice.speechVoices().map { code($0.language) })).sorted()

    /// "pt" for "pt-BR".
    private static func code(_ identifier: String) -> String {
        let code = identifier.split(separator: "-").first.map(String.init) ?? identifier
        return code == "nb" ? "no" : code
    }

    static func voice(_ language: String) -> AVSpeechSynthesisVoice? {
        // The person's own accent if they speak this language, else the usual one.
        let own = AVSpeechSynthesisVoice.currentLanguageCode()
        return AVSpeechSynthesisVoice(language: code(own) == language ? own : Language.regions[language])
            ?? AVSpeechSynthesisVoice.speechVoices().first { code($0.language) == language }
    }
}

extension Voice {
    /// Speaks when there is no Mac.
    static let builtIn = Voice(
        id: "built-in", name: "Built-in voice", takes: [], cleanSeconds: 0, ready: true, reference: [:])
}
