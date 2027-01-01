import AVFoundation
import AppKit
import Observation

enum Tab: String, CaseIterable { case teach = "Teach", speak = "Speak" }

/// One request in the Speak thread and the audio that answered it.
struct Turn: Identifiable {
    let id = UUID()
    let voiceID: String
    let voiceName: String
    let text: String
    var sentences: [String] = []
    var clips: [AVAudioPCMBuffer] = []
    var peaks: [Float] = []
    var total = 0
    var playing: Int?
    var path: String?
    var duration: Double?
    var error: String?
    var finished = false
}

@MainActor @Observable
final class AppModel {
    var voices: [Voice] = []
    var models: [Model] = []
    var selection: String?
    var tab = Tab.teach
    var error: String?
    var note: String?

    // Kept here, not in @State: that macro needs Xcode, and this builds with the command line tools.
    var creating = false
    var newName = ""
    var consent = false
    var deleting: String?

    var language = "en"
    var lineIndex = 0
    var recording = false
    var liveWords = true
    var heard = ""
    var levels: [Float] = []
    var micDenied = Recorder.permission == .denied
    private var replacing: String?
    private var recordingVoice: String?
    private var take = 0
    private var finishing = false

    var text = ""
    var model = "voxcpm2-8bit"
    var style = ""
    var showStyle = false
    var generating = false
    var progress: Progress?
    var turns: [Turn] = []

    private let engine = Engine()
    private let recorder = Recorder()
    private let player = Player()

    var voice: Voice? { voices.first { $0.id == selection } }
    var selectedModel: Model? { models.first { $0.id == model } }
    var thread: [Turn] { turns.filter { $0.voiceID == selection } }
    var lines: [String] { Lines.all[language] ?? [] }
    var line: String { lines[lineIndex % max(lines.count, 1)] }

    /// How many words of the shown line have been heard, in order. Small misses are skipped over.
    var wordsHeard: Int {
        let expected = Self.words(line)
        var next = 0
        for word in Self.words(heard) {
            if let match = expected[next..<min(next + 3, expected.count)].firstIndex(of: word) {
                next = match + 1
            }
        }
        return next
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split(separator: " ")
            .map { $0.filter { $0.isLetter || $0.isNumber } }
            .filter { !$0.isEmpty }
    }

    func load() async {
        await run {
            try await engine.start()
            voices = try await engine.voices()
            models = try await engine.models()
            if voice == nil { selection = voices.first?.id }
        }
    }

    func beginNewVoice() {
        newName = ""
        consent = false
        error = nil
        creating = true
    }

    func createVoice() async {
        await run {
            let voice = try await engine.createVoice(name: newName)
            voices = try await engine.voices()
            selection = voice.id
            tab = .teach
            creating = false
        }
    }

    func deleteVoice(_ id: String) async {
        await run {
            try await engine.deleteVoice(id)
            voices = try await engine.voices()
            selection = voices.first?.id
        }
    }

    func skipLine() {
        lineIndex = (lineIndex + 1) % lines.count
        replacing = nil
        heard = ""
        note = nil
    }

    func startRecording() {
        guard !recording, !finishing, selection != nil else { return }
        switch Recorder.permission {
        case .notDetermined:
            // Ask now; the next press records.
            Task { micDenied = !(await Recorder.requestPermission()) }
            return
        case .denied, .restricted:
            micDenied = true
            NSSound.beep()
            return
        default:
            micDenied = false
        }
        stopPlaying()  // Also keeps sentences still being generated out of the microphone.
        heard = ""
        levels = []
        note = nil
        take += 1
        let current = take
        do {
            liveWords = try recorder.start(
                language: language,
                onLevels: { [weak self] new in
                    MainActor.assumeIsolated {
                        guard let self, self.take == current else { return }
                        self.levels = Array((self.levels + new).suffix(64))
                    }
                },
                onWords: { [weak self] words in
                    MainActor.assumeIsolated {
                        guard let self, self.take == current else { return }
                        self.heard = words
                    }
                })
        } catch {
            self.error = error.localizedDescription
            return
        }
        recording = true
        recordingVoice = selection
    }

    func stopRecording() {
        guard recording else { return }
        let seconds = recorder.seconds
        recording = false
        finishing = true
        Task {
            // Keep capturing briefly so the last syllable is not cut off at release.
            try? await Task.sleep(for: .milliseconds(250))
            save(recorder.stop(), seconds: seconds)
            finishing = false
        }
    }

    private func save(_ url: URL?, seconds: Double) {
        guard let url, let voiceID = recordingVoice else { return }
        if seconds < 0.8 {
            try? FileManager.default.removeItem(at: url)
            note = "Hold the button for the whole line."
            return
        }
        let transcript = line
        let replaced = replacing
        // Read now: the next take overwrites the temporary file.
        let wav = try? Data(contentsOf: url)
        try? FileManager.default.removeItem(at: url)  // Recordings live only in the voice library.
        Task {
            await run {
                guard let wav else { throw EngineError("The recording could not be read.") }
                var updated = try await engine.addTake(voice: voiceID, wav: wav, transcript: transcript)
                guard let added = updated.takes.last else { return }
                if let issue = added.quality.issue {
                    note = "Saved but not used. \(issue)"
                } else {
                    if let replaced { updated = try await engine.deleteTake(voice: voiceID, take: replaced) }
                    replacing = nil
                    let used = updated.reference[added.language]?.contains(added.id) ?? false
                    note = used ? "Added to the reference." : "Kept as a spare. Your current reference scores higher."
                    lineIndex = (lineIndex + 1) % lines.count
                    heard = ""
                }
                voices = try await engine.voices()
            }
        }
    }

    /// Load a take's line again; the old take is removed once a clean new one arrives.
    func redo(_ take: Take) {
        language = take.language
        if let index = lines.firstIndex(of: take.transcript) { lineIndex = index }
        replacing = take.id
        heard = ""
        note = "Read the line again to replace that take."
    }

    func delete(_ take: Take) async {
        guard let id = selection else { return }
        await run {
            _ = try await engine.deleteTake(voice: id, take: take.id)
            voices = try await engine.voices()
        }
    }

    func playTake(_ path: String) {
        player.stop()
        clearPlaying()
        if let clip = try? Player.load(path) { player.enqueue(clip) {} }
    }

    func replay(_ turn: Turn) {
        player.stop()
        clearPlaying()
        guard let index = turns.firstIndex(where: { $0.id == turn.id }) else { return }
        turns[index].playing = 0
        for (sentence, clip) in turns[index].clips.enumerated() {
            queue(clip, sentence: sentence, turn: turn.id)
        }
    }

    func stopPlaying() {
        player.stop()
        clearPlaying()
    }

    private func clearPlaying() {
        for index in turns.indices { turns[index].playing = nil }
    }

    private func queue(_ clip: AVAudioPCMBuffer, sentence: Int, turn id: UUID) {
        player.enqueue(clip) { [weak self] in
            guard let self, let index = self.turns.firstIndex(where: { $0.id == id }) else { return }
            let done = self.turns[index].finished && sentence + 1 >= self.turns[index].clips.count
            self.turns[index].playing = done ? nil : sentence + 1
        }
    }

    func hearTest() {
        tab = .speak
        text = Lines.test[language] ?? ""
        send()
    }

    func send() {
        let request = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !generating, !request.isEmpty, let voice, voice.ready else { return }
        generating = true
        text = ""
        stopPlaying()
        var turn = Turn(voiceID: voice.id, voiceName: voice.name, text: request)
        turn.playing = 0
        turns.append(turn)
        Task { await generate(turn.id, voice: voice.id, text: request) }
    }

    private func generate(_ id: UUID, voice: String, text: String) async {
        let poll = Task {
            while !Task.isCancelled {
                progress = try? await engine.health().progress
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
        do {
            // The engine may have been stopped since launch.
            try await engine.start()
            try await engine.speak(voice: voice, text: text, model: model, style: style) { event in
                try self.apply(event, to: id)
            }
        } catch {
            update(id) { $0.error = error.localizedDescription }
        }
        update(id) { turn in
            turn.finished = true
            if turn.clips.isEmpty { turn.playing = nil }
        }
        poll.cancel()
        progress = nil
        generating = false
    }

    private func apply(_ event: SpeechEvent, to id: UUID) throws {
        switch event.event {
        case "audio":
            guard let path = event.path, let sentence = event.text, let index = event.index else { return }
            let clip = try Player.load(path)
            update(id) { turn in
                turn.sentences.append(sentence)
                turn.clips.append(clip)
                turn.peaks += Player.peaks(clip, count: max(6, Int(Double(clip.frameLength) / clip.format.sampleRate * 12)))
                turn.total = event.total ?? turn.total
            }
            // Keep playing along unless the listener pressed stop or started something else.
            if turns.first(where: { $0.id == id })?.playing != nil { queue(clip, sentence: index, turn: id) }
        case "done":
            update(id) { turn in
                turn.path = event.path
                turn.duration = event.duration
                turn.finished = true
            }
        default:
            update(id) { $0.error = event.error ?? "Generation failed." }
        }
    }

    private func update(_ id: UUID, _ change: (inout Turn) -> Void) {
        if let index = turns.firstIndex(where: { $0.id == id }) { change(&turns[index]) }
    }

    func cancel() async {
        stopPlaying()
        await run { try await engine.cancel() }
    }

    func copySetup() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Engine.mcpCommand, forType: .string)
        note = "Copied. Paste it into a terminal."
    }

    private func run(_ work: () async throws -> Void) async {
        do {
            error = nil
            try await work()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
