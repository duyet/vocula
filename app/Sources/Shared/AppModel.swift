import AVFoundation
import Observation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum Tab: String, CaseIterable { case teach = "Teach", speak = "Speak" }

/// A recorded take that has not reached the engine yet.
struct PendingTake: Identifiable {
    let id = UUID()
    let voice: String
    let wav: Data
    let transcript: String
    /// The take this one was recorded to replace.
    let replaces: String?
}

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
    /// The sentence being heard; -1 while a clip with an effect plays.
    var playing: Int?
    var file: URL?
    var effect = VoiceEffect.normal
    var duration: Double?
    var error: String?
    var finished = false
}

@MainActor @Observable
final class AppModel {
    var voices: [Voice] = []
    var models: [Model] = []
    var selection: String? {
        didSet { if selection != oldValue { replacing = nil } }
    }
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
    /// Takes that have not reached the engine, kept so they are not lost with the connection.
    var unsent: [PendingTake] = []
    /// A take is on its way to the engine. Only one at a time, so none overwrites another.
    var sending = false
    private var replacing: String?
    private var recordingVoice: String?
    private var recordingLine = ""
    private var recordingReplaces: String?
    private var take = 0
    private var finishing = false

    var text = ""
    var model = "voxcpm2-8bit"
    var style = ""
    var showStyle = false
    var generating = false
    var progress: Progress?
    var turns: [Turn] = []

    #if os(macOS)
    private var engine = Engine()
    var showingPhoneAccess = false
    var sharing: Sharing?
    #else
    private var engine = Engine(pairing: Pairing.saved)
    var pairing = Pairing.saved
    /// Running without a Mac.
    var demo = false
    /// A scanned or pasted link, waiting for the owner to confirm the Mac it names.
    var offer: Pairing?
    var link = ""
    var unreachable = false
    var unpaired = false
    /// The clip whose effect or export is being made.
    var rendering: UUID?
    private var playRequest = 0
    #endif
    private var job: String?
    private var generation: Task<Void, Never>?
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
        #if os(iOS)
        guard pairing != nil || demo else { return }
        unreachable = false
        unpaired = false
        #endif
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
            unsent.removeAll { $0.voice == id }
            voices.first { $0.id == id }?.takes.forEach { Engine.forget($0.path) }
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
        guard !sending else {
            note = "Still saving the last take. Try again in a moment."
            return
        }
        switch Recorder.permission {
        case .notDetermined:
            // Ask now; the next press records.
            Task { micDenied = !(await Recorder.requestPermission()) }
            return
        case .denied, .restricted:
            micDenied = true
            #if os(macOS)
            NSSound.beep()
            #endif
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
        recordingLine = line
        recordingReplaces = replacing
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
        // Read now: the next take overwrites the temporary file.
        let wav = try? Data(contentsOf: url)
        try? FileManager.default.removeItem(at: url)  // Recordings live only in the voice library.
        guard let wav else {
            error = "The recording could not be read."
            return
        }
        unsent.append(PendingTake(voice: voiceID, wav: wav, transcript: recordingLine, replaces: recordingReplaces))
        sendTake()
    }

    func sendTake() {
        guard !sending, !unsent.isEmpty else { return }
        sending = true  // Set before returning, so no new take can start in between.
        Task {
            // One that fails stays, and does not hold up the others.
            for pending in unsent { await upload(pending) }
            sending = false
        }
    }

    private func upload(_ pending: PendingTake) async {
        guard unsent.contains(where: { $0.id == pending.id }) else { return }
        let (voiceID, wav, transcript, replaced) = (pending.voice, pending.wav, pending.transcript, pending.replaces)
        let mac = engine.pairing
        await run {
            var updated = try await engine.addTake(voice: voiceID, wav: wav, transcript: transcript)
            unsent.removeAll { $0.id == pending.id }
            guard engine.pairing == mac else { return }  // Nothing more to do on a Mac since left.
            guard let added = updated.takes.last else { return }
            if let issue = added.quality.issue {
                note = "Saved but not used. \(issue)"
            } else {
                var kept = false  // The old take, if removing it fails.
                if let replaced, updated.takes.contains(where: { $0.id == replaced }) {
                    do {
                        updated = try await engine.deleteTake(voice: voiceID, take: replaced)
                    } catch {
                        kept = true
                    }
                }
                if replacing == replaced { replacing = nil }
                let used = updated.reference[added.language]?.contains(added.id) ?? false
                note = used ? "Added to the reference." : "Kept as a spare. Your current reference scores higher."
                #if os(iOS)
                if demo { note = "Saved on this device." }
                #endif
                if kept { note = "Saved. The old take could not be removed, so delete it in the list." }
                if line == transcript && replacing == nil {  // Not if another line or redo was chosen meanwhile.
                    lineIndex = (lineIndex + 1) % lines.count
                    heard = ""
                }
            }
            voices = try await engine.voices()
        }
    }

    /// A language picked by hand starts at its first line and drops any pending redo.
    func chooseLanguage(_ new: String) {
        guard new != language else { return }
        language = new
        lineIndex = 0
        replacing = nil
        heard = ""
        note = nil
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
        if replacing == take.id { replacing = nil }
        await run {
            _ = try await engine.deleteTake(voice: id, take: take.id)
            Engine.forget(take.path)
            voices = try await engine.voices()
        }
    }

    func playTake(_ path: String) {
        player.stop()
        clearPlaying()
        Task {
            await run {
                let clip = try Player.load(try await engine.file(path))
                player.enqueue(clip) {}
            }
        }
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
        #if os(iOS)
        playRequest += 1  // An effect still being made must no longer start playing.
        #endif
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
        let draft = text
        text = Lines.test[language] ?? ""
        send()
        text = draft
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
        job = turn.id.uuidString
        generation = Task { await generate(turn.id, voice: voice.id, text: request) }
    }

    private func generate(_ id: UUID, voice: String, text: String) async {
        let poll = Task {
            while !Task.isCancelled {
                progress = try? await engine.health().progress
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
        let mac = engine.pairing
        do {
            // The engine may have been stopped since launch.
            try await engine.start()
            #if os(macOS)
            let chosen: String? = model
            #else
            let chosen: String? = nil
            #endif
            try await engine.speak(voice: voice, text: text, model: chosen, style: style, job: id.uuidString) { event in
                try await self.apply(event, to: id)
            }
        } catch is CancellationError {
            update(id) { $0.error = "Cancelled." }  // Asked for, so no banner.
        } catch {
            if engine.pairing == mac { report(error) }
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

    private func apply(_ event: SpeechEvent, to id: UUID) async throws {
        switch event.event {
        case "audio":
            guard let path = event.path, let sentence = event.text, let index = event.index else { return }
            let clip = try Player.load(try await engine.file(path))
            update(id) { turn in
                turn.sentences.append(sentence)
                turn.clips.append(clip)
                turn.peaks += Player.peaks(clip, count: max(6, Int(Double(clip.frameLength) / clip.format.sampleRate * 12)))
                turn.total = event.total ?? turn.total
            }
            // Keep playing along unless the listener pressed stop or started something else.
            if turns.first(where: { $0.id == id })?.playing != nil { queue(clip, sentence: index, turn: id) }
        case "done":
            var file: URL?
            if let path = event.path { file = try await engine.file(path) }
            update(id) { turn in
                turn.file = file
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
        guard let job else { return }
        await run { try await engine.cancel(job: job) }
    }

    #if os(macOS)
    func copySetup() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Engine.mcpCommand, forType: .string)
        note = "Copied. Paste it into a terminal."
    }

    func showPhoneAccess() async {
        await run { sharing = try await engine.sharing() }
        showingPhoneAccess = true
    }

    func setPhoneAccess(_ enabled: Bool) async {
        await run { sharing = try await engine.setSharing(enabled) }
    }

    func copyPairingLink() {
        guard let link = sharing?.link else { return }
        // Still reaches the iPhone by Universal Clipboard; clipboard managers are asked not to keep it.
        let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        NSPasteboard.general.declareTypes([.string, concealed], owner: nil)
        NSPasteboard.general.setString(link, forType: .string)
        NSPasteboard.general.setString("", forType: concealed)
    }

    func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
    }
    #else
    func offerPairing(_ text: String) {
        offer = Pairing(link: text)
        error = offer == nil ? "That is not a Vocula pairing link." : nil
    }

    func acceptPairing() {
        guard let offer else { return }
        switchMac(offer)
        link = ""
        Task { await load() }
    }

    func unpair() {
        switchMac(nil)
    }

    func startDemo() {
        switchMac(nil, demo: Demo())
        demo = true
        Task { await load() }
    }

    private func switchMac(_ new: Pairing?, demo stand: Demo? = nil) {
        stopPlaying()
        generation?.cancel()  // Before closing: a closed connection must not be used again.
        Demo.clear()
        Pairing.save(new)
        engine.close()
        Engine.clearCache()
        try? FileManager.default.removeItem(at: exportFolder)
        engine = Engine(pairing: new, demo: stand)
        demo = false
        pairing = new
        offer = nil
        voices = []
        models = []
        turns = []
        selection = nil
        unsent = []
        error = nil
        unreachable = false
        unpaired = false
    }

    func openSettings() {
        UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
    }

    /// Never offered over text the person wrote.
    var canSurprise: Bool { text.isEmpty || Lines.surprise.values.joined().contains(text) }

    func surprise() {
        if let line = Lines.surprise[language]?.filter({ $0 != text }).randomElement() { text = line }
    }

    /// Play a finished clip, with its effect if it has one.
    func play(_ turn: Turn) {
        if turn.effect == .normal {
            replay(turn)
        } else {
            Task { await playEffect(turn.id) }
        }
    }

    func choose(_ effect: VoiceEffect, for id: UUID) {
        update(id) { turn in
            turn.effect = effect
            turn.error = nil
        }
        if let turn = turns.first(where: { $0.id == id }) { play(turn) }
    }

    private func playEffect(_ id: UUID) async {
        stopPlaying()
        let request = playRequest
        guard let url = await render(id, as: .wav), request == playRequest, let clip = try? Player.load(url)
        else { return }
        update(id) { $0.playing = -1 }
        player.enqueue(clip) { [weak self] in self?.update(id) { $0.playing = nil } }
    }

    /// A copy of the clip with its effect applied, made off the main thread.
    func render(_ id: UUID, as format: AudioFormat) async -> URL? {
        guard rendering == nil, let turn = turns.first(where: { $0.id == id }), let file = turn.file
        else { return nil }
        rendering = id
        defer { rendering = nil }
        let effect = turn.effect
        let name = clipName(voice: turn.voiceName, text: turn.text, effect: effect)
        update(id) { $0.error = nil }
        do {
            return try await Task.detached { try renderClip(file, effect: effect, format: format, name: name) }.value
        } catch {
            update(id) { turn in
                turn.effect = .normal
                turn.error = effect == .normal ? "Couldn't export this clip." : "Couldn't apply \(effect.rawValue)."
            }
            return nil
        }
    }
    #endif

    private func run(_ work: () async throws -> Void) async {
        // Switching Macs cancels requests to the old one; those errors say nothing about the new one.
        let mac = engine.pairing
        do {
            error = nil
            try await work()
            #if os(iOS)
            unreachable = false
            #endif
        } catch {
            if engine.pairing == mac { report(error) }
        }
    }

    private func report(_ error: Error) {
        #if os(iOS)
        // A rejected certificate surfaces as "cancelled": this is no longer the Mac that was paired.
        if (error as? EngineError)?.unpaired == true || (error as? URLError)?.code == .cancelled {
            unpaired = true
            return
        }
        if error is URLError {
            unreachable = true
            return
        }
        #endif
        self.error = error.localizedDescription
    }
}
