import Accessibility
import AVFoundation
import Observation
#if os(macOS)
import AppKit
import Network
#else
import UIKit
#endif

enum Tab { case teach, speak }

/// A recorded take that has not reached the engine yet.
struct PendingTake: Identifiable {
    let id = UUID()
    let voice: String
    /// The voice's name, for when the voice itself is out of reach.
    let name: String
    let wav: Data
    let transcript: String
    let language: String
    /// The take this one was recorded to replace.
    let replaces: String?
}

/// One request in the Speak thread and the audio that answered it.
struct Turn: Identifiable {
    var id = UUID()
    let voiceID: String
    let voiceName: String
    let text: String
    var made = Date()
    /// The model that spoke it. Absent when that is not known, as in a clip kept by an older app.
    var model: String?
    /// The recordings of the voice when it was made. Absent in a clip kept by an older app.
    var takes: [String]?
    /// Stopped before its last sentence, or cut short when the Mac went away: it is what was said until then.
    var stopped = false
    var sentences: [String] = []
    /// The sound of each sentence. Empty for a clip of another day until it is played.
    var clips: [AVAudioPCMBuffer] = []
    /// Where the words of each sentence start, if the voice tells.
    var marks: [[Mark]] = []
    var peaks: [Float] = []
    var total = 0
    /// The sentence being heard; -1 while a clip with an effect plays.
    var playing: Int?
    var file: URL?
    var effect = VoiceEffect.normal
    var duration: Double?
    var error: String?
    var finished = false

    /// The clip is being heard, not just made.
    var sounding: Bool { playing.map { $0 < clips.count } ?? false }
}

/// A free-speech take, waiting for its words to be checked before it is saved.
struct Pending {
    let voice: String
    let name: String
    let wav: Data
    var text: String
    var language: String
    let replaces: String?

    var take: PendingTake {
        PendingTake(
            voice: voice, name: name, wav: wav, transcript: text.trimmingCharacters(in: .whitespacesAndNewlines),
            language: language, replaces: replaces)
    }
}

/// What came of the last upload to a voice, and the takes it added.
struct UploadNote { let voice: String; let text: String; let takes: [String] }

/// What a recording is for.
enum Use { case take, dictation }

#if os(iOS)
/// The pages about voice models.
enum ModelsPage: Hashable { case list, one(String), compare, downloads }
enum MenuPage: Hashable { case unlock, advanced, mac, models(ModelsPage) }
#endif

@MainActor @Observable
final class AppModel {
    var voices: [Voice] = []
    var models: [Model] = []
    var selection: String? {
        didSet {
            guard selection != oldValue else { return }
            replacing = nil
            leaveComparison()
            modelChanged()
        }
    }
    var tab = Tab.speak
    var error: String?
    var note: String?

    // Kept here, not in @State: that macro needs Xcode, and this builds with the command line tools.
    var creating = false
    var newName = ""
    var consent = false
    var deleting: String?
    var pickingFiles = false
    /// The same from the page of a voice that speaks, which has its own file picker.
    var pickingMore = false
    /// The voice whose recorder is open in place of the drop area.
    var recorderFor: String?
    /// Set while uploaded files are read and checked, and afterwards what came of them.
    var uploading: String?
    var uploadNote: UploadNote?
    var dropTargeted = false
    /// The take whose words are being corrected.
    var editing: (take: String, words: String)?
    /// The take whose measures are open.
    var inspecting: String?
    /// The sound of the takes in use, for drawing.
    private(set) var takePeaks: [String: [Float]] = [:]
    /// Seconds of the recording in progress, for the meter.
    var recorded = 0.0

    /// The language picked in the drop-down, or "auto"; empty until someone picks one.
    private var choice = UserDefaults.standard.string(forKey: "language") ?? ""
    /// Whether Apple can turn speech in the chosen language into words on this device.
    var appleListens = false
    var speechModel: SpeechModel?
    var pending: Pending?
    var transcribing = false
    var heardLanguage: String?
    var liveStatus: String?
    var secondsLeft: Int?
    /// The person's own choice for the typed text, over what was detected.
    var spoken: String?
    private(set) var use = Use.take
    private var locked: String?
    private var typed = ""
    private var clock: Task<Void, Never>?
    private var listening: Task<Void, Never>?
    var lineIndex = 0
    var recording = false
    var liveWords = true
    var heard = ""
    /// The last 64 levels of the recording, and how many there were in all.
    var levels: [Float] = []
    var levelCount = 0
    var micDenied = Recorder.permission == .denied
    /// Takes that have not reached the engine, kept so they are not lost with the connection.
    var unsent: [PendingTake] = []
    /// A take is on its way to the engine. Only one at a time, so none overwrites another.
    var sending = false
    private var replacing: String?
    private var recordingVoice: Voice?
    private var recordingLine = ""
    private var recordingLanguage = ""
    private var recordingReplaces: String?
    private var take = 0
    private var finishing = false

    var text = ""
    var style = ""
    /// The person describes the style in their own words.
    var writingStyle = false
    /// What the next clips get. An iPhone chooses it for each clip instead.
    private(set) var effect = VoiceEffect.normal
    var generating = false
    var progress: Progress?
    var turns: [Turn] = []
    /// The clip on screen: the last one made or played since the app opened.
    private var shown: UUID?
    /// The clip whose effect or export is being made.
    var rendering: UUID?
    private var playRequest = 0

    private(set) var catalogue: Catalogue?
    #if DEBUG
    /// The catalogue is made up, so what the engine says does not count.
    private var staged = false
    #endif
    /// The Compare page, while it is open.
    var comparison: Comparison?
    /// How often each model was picked in a comparison, by voice. Kept on this device only.
    private(set) var picks = UserDefaults.standard.dictionary(forKey: "picks") as? [String: [String: Int]] ?? [:] {
        didSet { UserDefaults.standard.set(picks, forKey: "picks") }
    }

    /// The Models page is open, beside the voices. On an iPhone it is in Settings.
    var browsing = false {
        didSet {
            guard !browsing else { return }
            endComparison()
            #if os(macOS)
            listing = nil
            arrived = []
            freed = nil
            #else
            modelsPath = []
            #endif
        }
    }
    /// The size picked on the page of a model.
    var size: String?
    /// How the list is sorted and filtered.
    var shelf = Shelf()
    /// The last test sentence on a model's page.
    private(set) var tried: (build: String, clip: UUID)?
    /// The likeness marks that slid to their place already.
    var placed: Set<String> = []
    /// When the download under way was first seen, and how much was there by then.
    private var pace: (build: String, since: Date, from: Double)?

    /// The first page, until the person has begun.
    private(set) var welcoming = !UserDefaults.standard.bool(forKey: "welcomed")

    #if os(macOS)
    private var engine = Engine()
    /// The mark being struck, over the first screen.
    var opening = true
    var showingSettings = false
    var sharing: Sharing?
    /// Set while the sandboxed app waits for the engine or its data folder.
    var setup: Setup?
    /// The model whose page is open.
    var listing: String? { didSet { size = nil } }
    private(set) var online = true
    /// The downloads that ended while the page was open.
    private(set) var arrived: Set<String> = []
    /// The build that will be removed once the person says so.
    var removal: String?
    /// What is ticked in the clean-up, while it is open, and why some of it could not be removed, by model.
    var cleaning: Set<String>?
    private(set) var leftovers: [String: String] = [:]
    private(set) var removing = false
    /// What the last removal gave back, in bytes.
    private(set) var freed: Double?
    /// The build a clip waits for, and whether that clip started its download.
    private var awaited: (build: String, ours: Bool)?
    #else
    private static var savedUse: Bool { UserDefaults.standard.object(forKey: "usesMac") as? Bool ?? true }
    private var engine = Engine.current(savedUse ? Pairing.saved : nil)
    /// The Mac that makes the speech, if the person chose to pair one.
    var pairing = Pairing.saved
    /// Off: the device works on its own although a Mac is paired.
    private(set) var usesMac = savedUse
    /// The Mac could not be reached, so the device works on its own until it can.
    var away = false
    /// Reaching for the Mac, or reading the recordings on this device.
    private(set) var loading = false
    private var loadAgain = false
    /// Settings is open.
    var showingMenu = false
    private let store = ClipStore()
    /// What clips are shared as.
    var shareFormat = AudioFormat(rawValue: UserDefaults.standard.string(forKey: "shareFormat") ?? "") ?? .m4a {
        didSet { UserDefaults.standard.set(shareFormat.rawValue, forKey: "shareFormat") }
    }
    let unlock = Unlock()
    /// The day's free clips are used up.
    var showingUnlock = false
    var menuPath: [MenuPage] = []
    /// An iPad: the pages on top of its list of models.
    var modelsPath: [ModelsPage] = []
    /// An iPad: the voices are beside the screen.
    var wide = false
    /// A scanned or pasted link, waiting for the owner to confirm the Mac it names.
    var offer: Pairing?
    var linkProblem: String?
    var unpairing = false
    /// Takes recorded on this device that the paired Mac does not have.
    var takesHere = 0
    var movingTakes = false
    /// Set on pairing, so that the offer to move them is made once.
    var offersMove = false
    private var newlyPaired = false
    var unreachable = false
    var unpaired = false
    #endif
    private var job: String?
    private var generation: Task<Void, Never>?
    private let recorder = Recorder()
    let player = Player()

    var voice: Voice? { voices.first { $0.id == selection } }
    /// What speaks for the voice: the model chosen for it, or the default if there is none or it is gone.
    var selectedModel: Model? { models.first { $0.id == voice?.model } ?? models.first { $0.default } }
    /// The voice's own model is not offered any more.
    var modelGone: Bool {
        guard let chosen = voice?.model, !models.isEmpty else { return false }
        return !models.contains { $0.id == chosen }
    }
    /// Whether what speaks can be told how to sound.
    var takesStyle: Bool { !standalone && selectedModel?.styles != false }
    /// Working without a Mac. Never so on the Mac itself.
    var standalone: Bool { engine.standalone != nil }
    /// Who says the text: the chosen voice, or without a Mac the one built into the device.
    var speaker: Voice? { standalone ? .builtIn : voice }
    /// The voice whose recordings are on the page, which may not be made yet.
    var taught: Voice? { creating ? .new(newName) : voice }
    /// What goes with it: "The voice, its 4 recordings and its 2 clips." A Mac keeps the clips in its folder.
    var belongings: String {
        guard let doomed else { return "" }
        #if os(macOS)
        let clips = 0
        #else
        let clips = turns.filter { $0.voiceID == doomed.id }.count
        #endif
        func count(_ number: Int, _ what: String) -> String { number == 1 ? "its \(what)" : "its \(number) \(what)s" }
        return clips == 0 ? "The voice and \(count(doomed.takes.count, "recording"))."
            : "The voice, \(count(doomed.takes.count, "recording")) and \(count(clips, "clip"))."
    }
    /// The voice that will be deleted once the person says so.
    var doomed: Voice? { voices.first { $0.id == deleting } }
    var thread: [Turn] { turns.filter { $0.voiceID == speaker?.id } }
    var languages: [String] {
        if standalone { return BuiltInVoice.languages }
        return selectedModel?.codes ?? ["en", "vi"]  // Also before the models load.
    }
    /// Only the speech model on a Mac can tell which language is spoken.
    var offersAuto: Bool { !standalone }
    var language: String {
        choice == Language.auto && offersAuto || languages.contains(choice) ? choice : Language.device(among: languages)
    }
    /// The language whose recordings are shown as what the model hears.
    var heardIn: String { language == Language.auto ? Language.device(among: languages) : language }
    /// A language without practice lines is taught by saying anything.
    var lines: [String] { Lines.passages(language) }
    var line: String { lines.isEmpty ? "" : lines[lineIndex % lines.count] }
    var speechReady: Bool { speechModel?.state == "ready" }
    var needsSpeechModel: Bool { !appleListens && speechModel != nil && !speechReady }
    var dictating: Bool { recording && use == .dictation }
    /// Released, but the last words are still on their way into the text box.
    var finishingDictation: Bool { finishing && use == .dictation }

    /// What a newer app or model is, and whether it is mentioned now. It waits while something is being made,
    /// recorded, read, sent, compared or downloaded.
    let updates = UpdateWatch()
    var notice: Update? {
        var working = comparison?.round != nil || generating || recording || finishing || sending || pending != nil || transcribing || turns.contains { $0.playing != nil } || uploading != nil
        #if os(macOS)
        working = working || catalogue?.busy == true || speechModel?.state == "downloading"
        #else
        working = working || movingTakes
        #endif
        return updates.next(working: working, voiceLanguages: voices.compactMap(\.language))
    }
    var textLanguage: String {
        if let spoken, languages.contains(spoken) { return spoken }
        return Language.detect(text, among: languages)
            ?? (language == Language.auto ? Language.device(among: languages) : language)
    }

    func choose(language code: String) {
        choice = code
        UserDefaults.standard.set(code, forKey: "language")
        lineIndex = 0
        heard = ""
        heardLanguage = nil
        replacing = nil
        note = nil
        refreshListening()
    }

    /// For the voice on the page. The Mac remembers it, for its phones and Claude Code too.
    func choose(model id: String) async {
        guard let voice else { return }
        let before = language
        await run {
            _ = try await engine.setModel(voice: voice.id, model: id)
            voices = try await engine.voices()
        }
        modelChanged()
        if before != Language.auto, !languages.contains(before) {
            note = "\(selectedModel?.label ?? "This model") cannot speak \(Language.name(before))."
        }
    }

    /// The Mac may have given the voice on the page another model meanwhile.
    func learn(_ models: [Model]) {
        self.models = models
        modelChanged()
    }

    /// Another voice or another model may take no style, or speak other languages.
    private func modelChanged() {
        if selectedModel?.styles == false { style = "" }
        refreshListening()
    }

    private func refreshListening() {
        appleListens = language != Language.auto && Language.recognizer(language) != nil && !Recorder.recognitionRefused
    }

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

    static func words(_ text: String) -> [String] {
        text.lowercased().split(separator: " ")
            .map { $0.filter { $0.isLetter || $0.isNumber } }
            .filter { !$0.isEmpty }
    }

    func load() async {
        #if os(iOS)
        if turns.isEmpty { turns = store.turns() }
        Task { await updates.check() }
        loadAgain = true
        guard !loading else { return }  // The one under way starts over, as the Mac may have changed.
        loading = true
        defer { loading = false }
        while loadAgain {
            loadAgain = false
            unreachable = false
            unpaired = false
            if let pairing, usesMac, standalone { await lookForMac(pairing) }
            await run(fetch)
            if unreachable, !loadAgain {  // The device never waits for a Mac that is away.
                use(Engine.current(nil))
                away = true
                await run(fetch)
            }
        }
        #else
        setup = await engine.missingSetup()
        if setup != nil { return }
        await run(fetch)
        #endif
    }

    private func fetch() async throws {
        try await engine.start()
        voices = try await engine.voices()
        learn(try await engine.models())
        #if os(iOS)
        if !standalone {  // Clips of a voice that was deleted on the Mac.
            deleteClips { clip in clip.voiceID != Voice.builtIn.id && !voices.contains { $0.id == clip.voiceID } }
        }
        if voice == nil, !standalone {
            let last = UserDefaults.standard.string(forKey: "voice")
            selection = voices.first { $0.id == last }?.id
        }
        takesHere = standalone ? 0 : ((try? Standalone().voices()) ?? []).reduce(0) { $0 + $1.takes.count }
        if takesHere > 0, newlyPaired { offersMove = true }
        if !standalone { newlyPaired = false }
        #else
        if voices.isEmpty, !creating { beginNewVoice() }
        #endif
        if voice == nil { selection = voices.first?.id }
        // A phone needs it too, to know the model of each voice before the Models page opens. A device without a
        // Mac has the built-in voice only.
        if !standalone {
            do {
                take(try await engine.catalogue())
            } catch let error as EngineError where error.older && engine.pairing != nil {
                // The Mac has Vocula 0.1.5 or older. Everything but the Models page works with it.
            }
        }
        // Every voice of the Mac is known now, so the picks of a voice that is gone can go.
        // Never while a Mac is away: the device then lists its own voices only.
        if !standalone { picks = VoicePage.kept(picks, among: voices.map(\.id)) }
        speechModel = try await engine.speechModel()  // Last: a failure shows, and can be retried.
    }

    /// From the first page to the app, which opens where there is something to do.
    func begin() {
        UserDefaults.standard.set(true, forKey: "welcomed")
        welcoming = false
    }

    /// No form: a name that is free, and the page where the first recording is made.
    func beginNewVoice() {
        stopRecording()  // It belongs to the voice on the page.
        consent = false
        error = nil
        creating = true
        browsing = false
        let names = Set(voices.map { $0.name.lowercased() })
        newName = (["My voice"] + (2...99).map { "My voice \($0)" }).first { !names.contains($0.lowercased()) } ?? ""
        note = nil
        tab = .teach
        #if os(iOS)
        showingMenu = false
        #endif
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
            #if os(iOS)
            deleteClips { $0.voiceID == id }  // Before anything else can fail: no list would show them again.
            #endif
            unsent.removeAll { $0.voice == id }
            picks[id] = nil
            voices.first { $0.id == id }?.takes.forEach { Engine.forget($0.path) }
            voices = try await engine.voices()
            selection = voices.first?.id
            #if os(iOS)
            tab = .speak  // The page of a voice that is gone.
            #else
            if voices.isEmpty { beginNewVoice() }
            #endif
        }
    }

    func downloadSpeechModel() async {
        await run { speechModel = try await engine.downloadSpeechModel() }
    }

    /// Follows the speech model while its notice is on screen: the download may be started elsewhere.
    func watchSpeechModel() async {
        while !Task.isCancelled, needsSpeechModel {
            try? await Task.sleep(for: .seconds(2))
            if let now = try? await engine.speechModel() { speechModel = now }
        }
    }

    func skipLine() {
        guard !lines.isEmpty else { return }
        lineIndex = (lineIndex + 1) % lines.count
        replacing = nil
        heard = ""
        note = nil
    }

    /// `held` while a key is down, which nobody keeps down through a question about the microphone.
    func startRecording(for use: Use = .take, held: Bool = false) {
        guard !recording, !finishing, use == .dictation || selection != nil else { return }
        if use == .dictation, !appleListens, !speechReady {
            note = standalone
                ? "This device cannot write down \(Language.name(language)) yet. Type the words instead."
                : "Dictation in \(Language.name(language)) needs the speech model. Get it in Add audio."
            return
        }
        guard use == .dictation || !sending else {
            note = "Still saving the last take. Try again in a moment."
            return
        }
        switch Recorder.permission {
        case .notDetermined:
            Task {
                micDenied = !(await Recorder.requestPermission())
                refreshListening()
                if !micDenied, !held { startRecording(for: use) }
            }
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
        if use == .take {
            // A take waiting for its words is the person's recording: never drop it without saying so.
            if let pending, let owner = voices.first(where: { $0.id == pending.voice }) {
                note = "Save or discard the take waiting on \(owner.name) first."
                return
            }
            pending = nil  // Only left over from a voice that was deleted.
        }
        stopPlaying()  // Also keeps sentences still being generated out of the microphone.
        self.use = use
        typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        heard = ""
        heardLanguage = nil
        locked = nil
        liveStatus = nil
        levels = []
        levelCount = 0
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
                        self.levelCount += new.count
                        self.recorded = self.recorder.seconds
                    }
                },
                onWords: { [weak self] words in
                    MainActor.assumeIsolated {
                        guard let self, self.take == current else { return }
                        self.show(words)
                    }
                })
        } catch {
            self.error = error.localizedDescription
            return
        }
        recording = true
        recorded = 0
        recordingVoice = voice
        if use == .take { recorderFor = selection }  // The hot key can start one from the drop area.
        recordingLine = line
        recordingLanguage = language  // The menu is enabled again before the take is read.
        recordingReplaces = replacing
        // A long take would swamp the reference clip, so free speech stops by itself.
        let limit: Double = use == .dictation ? 60 : lines.isEmpty ? 18 : 30
        secondsLeft = Int(limit)
        let words = use == .take && liveWords ? Self.words(line).count : 0
        clock = Task {
            var quiet = 0
            while !Task.isCancelled, take == current, recording {
                // A second after the last word was heard, the text is read and nobody has to tap Done.
                quiet = words > 0 && wordsHeard == words ? quiet + 1 : 0
                if quiet > 5 { return stopRecording() }
                secondsLeft = max(0, Int((limit - recorder.seconds).rounded(.up)))
                if recorder.seconds >= limit { return stopRecording() }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        // Where Apple cannot listen, the Mac's speech model reads the recording again and again.
        // A phone does not send its growing recording over the network; it waits for the release.
        #if os(macOS)
        if !liveWords, speechReady { listening = Task { await listen(current) } }
        #endif
    }

    private func listen(_ current: Int) async {
        while !Task.isCancelled, take == current, recording {
            try? await Task.sleep(for: .seconds(1))
            guard recorder.seconds >= 1.5, take == current, recording else { continue }
            let asked = language == Language.auto ? locked : language
            guard let result = try? await engine.transcribe(wav: recorder.snapshot(), language: asked, model: selectedModel?.id),
                  take == current, recording
            else { continue }
            liveStatus = result.busy ? "Busy speaking, words follow" : nil
            guard !result.busy, let code = result.language else { continue }
            heardLanguage = code
            if recorder.seconds >= 3 { locked = code }  // Stop it flipping between passes.
            show(result.text)
        }
    }

    private func show(_ words: String) {
        heard = words
        if use == .dictation { text = [typed, words].filter { !$0.isEmpty }.joined(separator: " ") }
    }

    func stopRecording() {
        guard recording else { return }
        let seconds = recorder.seconds
        recording = false
        finishing = true
        clock?.cancel()
        listening?.cancel()
        secondsLeft = nil
        Task {
            // Keep capturing briefly so the last syllable is not cut off at release.
            try? await Task.sleep(for: .milliseconds(250))
            let wav = recorder.snapshot()
            if let url = recorder.stop() { try? FileManager.default.removeItem(at: url) }  // Nothing stays on disk.
            await finish(wav, seconds: seconds)
            take += 1  // A late result from this recording must not refill what was just sent.
            liveStatus = nil
            finishing = false
        }
    }

    /// Forget what was read so far, and read the same text from its start.
    func restartRecording() {
        guard recording, use == .take else { return }
        take += 1  // Nothing late from the first try counts for the second.
        recording = false
        clock?.cancel()
        listening?.cancel()
        if let url = recorder.stop() { try? FileManager.default.removeItem(at: url) }
        startRecording()
    }

    private func finish(_ wav: Data, seconds: Double) async {
        if seconds < 0.8 {
            note = use == .dictation ? "That was too short. Try again and talk." : "That was too short. Read the whole text."
            return
        }
        if use == .take, !recordingLine.isEmpty, let owner = recordingVoice {
            unsent.append(PendingTake(
                voice: owner.id, name: owner.name, wav: wav, transcript: recordingLine, language: recordingLanguage,
                replaces: recordingReplaces))
            sendTake()
            return
        }
        guard let (words, code) = await words(of: wav) else {
            note = "No speech heard."
            return
        }
        if use == .dictation {
            show(words)
            spoken = code
        } else if let owner = recordingVoice {
            let take = Pending(
                voice: owner.id, name: owner.name, wav: wav, text: words, language: code, replaces: recordingReplaces)
            if standalone, !voices.contains(where: { $0.id == owner.id }) {
                unsent.append(take.take)  // Its Mac went away meanwhile, and the page to check the words with it.
                sendTake()
            } else {
                pending = take
            }
        }
    }

    /// The words of a finished recording: Apple's if it was listening, else the speech model's.
    /// Without either, the words are left for the person to type. Nil means nobody spoke.
    private func words(of wav: Data) async -> (String, String)? {
        let chosen = recordingLanguage == Language.auto ? nil : recordingLanguage
        let fallback = chosen ?? Language.device(among: languages)
        if liveWords, !heard.isEmpty, let chosen { return (heard, chosen) }
        guard speechReady else { return (heard, fallback) }
        transcribing = true
        defer { transcribing = false }
        for _ in 0..<60 {
            do {
                let result = try await engine.transcribe(wav: wav, language: chosen, model: selectedModel?.id)
                if !result.busy { return result.language.map { (result.text, $0) } }
                liveStatus = "Busy speaking, words follow"
                try? await Task.sleep(for: .seconds(2))
            } catch {
                report(error)
                break
            }
        }
        return (heard, fallback)
    }

    /// The person corrected the language of a take they have not saved: listen again in it.
    func relisten(in code: String) async {
        guard var take = pending else { return }
        take.language = code
        // Words heard in the other language must never be saved under this one.
        if speechReady { take.text = "" }
        pending = take
        note = nil
        guard speechReady else { return }
        transcribing = true
        defer { transcribing = false }
        await run {
            let result = try await engine.transcribe(wav: take.wav, language: code, model: selectedModel?.id)
            guard pending?.wav == take.wav else { return }
            if result.busy || result.text.isEmpty {
                note = "No words in \(Language.name(code)) yet. Type them, or choose the language again."
            } else {
                pending?.text = result.text
            }
        }
    }

    func savePending() {
        guard let take = pending?.take, !take.transcript.isEmpty else { return }
        pending = nil
        unsent.append(take)
        sendTake()
    }

    /// Those that can be saved now: on a Mac only for a voice it has, and on this device always.
    var sendable: [PendingTake] {
        standalone ? unsent : unsent.filter { take in voices.contains { $0.id == take.voice } }
    }

    /// Save on this device what only the app's memory holds, before it stops working with a Mac.
    /// Each take stays with its voice, so that moving it later brings it there.
    func keepTakes(in store: Standalone) throws {
        if let take = pending?.take { unsent.append(take) }
        pending = nil
        for take in unsent {
            try store.hold(voice: take.voice, name: take.name)
            _ = try store.addTake(
                voice: take.voice, wav: take.wav, transcript: take.transcript, language: take.language)
            unsent.removeAll { $0.id == take.id }
        }
    }

    func sendTake() {
        guard !sending, !sendable.isEmpty else { return }
        sending = true  // Set before returning, so no new take can start in between.
        Task {
            // One that fails stays, and does not hold up the others.
            for pending in sendable { await upload(pending) }
            sending = false
        }
    }

    private func upload(_ pending: PendingTake) async {
        guard unsent.contains(where: { $0.id == pending.id }) else { return }
        let (voiceID, wav, transcript, replaced) = (pending.voice, pending.wav, pending.transcript, pending.replaces)
        let mac = engine.pairing
        await run {
            try engine.standalone?.hold(voice: voiceID, name: pending.name)  // Its Mac may have gone meanwhile.
            var updated = try await engine.addTake(
                voice: voiceID, wav: wav, transcript: transcript, language: pending.language)
            unsent.removeAll { $0.id == pending.id }
            guard engine.pairing == mac else { return }  // Nothing more to do on a Mac since left.
            guard let added = updated.takes.last else { return }
            if let issue = added.quality.issue {
                note = "Saved but not used. \(issue)"
            } else {
                var kept: String?  // Why the old take is still there, if it is.
                if let replaced, let old = updated.takes.first(where: { $0.id == replaced }) {
                    if old.language != added.language {
                        // A take in one language must not be lost to one in another.
                        kept = "Saved. The \(Language.name(old.language)) take was kept, as this one is \(Language.name(added.language))."
                    } else {
                        do {
                            updated = try await engine.deleteTake(voice: voiceID, take: replaced)
                        } catch {
                            kept = "Saved. The old take could not be removed, so delete it in the list."
                        }
                    }
                }
                if replacing == replaced { replacing = nil }
                let used = updated.reference[added.language]?.contains(added.id) ?? false
                note = used ? "Added to the reference." : "Kept as a spare. The recordings in use are better."
                if standalone { note = "Saved on this device." }
                if let kept { note = kept }
                #if os(iOS)
                if tab == .speak { note = nil }  // About a page that was left, and not about speaking.
                #endif
                // Not if another line or redo was chosen meanwhile.
                if !lines.isEmpty && line == transcript && replacing == nil {
                    lineIndex = (lineIndex + 1) % lines.count
                    heard = ""
                }
            }
            voices = try await engine.voices()
        }
    }

    var recorderOpen: Bool {
        recorderFor == selection || recording || transcribing || pending?.voice == selection
    }

    /// Takes from audio files, checked like recorded ones.
    func addFiles(_ urls: [URL]) async {
        guard let id = selection, uploading == nil, !urls.isEmpty else { return }
        uploadNote = nil
        recorderFor = nil
        defer { uploading = nil }
        let before = Set(voice?.takes.map(\.id) ?? [])
        var added = 0
        var leftOut: [String: Int] = [:]
        var problems: [String] = []
        var words = true
        for (number, url) in urls.enumerated() {
            let name = url.lastPathComponent
            uploading = "Checking \(name)…" + (urls.count > 1 ? " (\(number + 1) of \(urls.count))" : "")
            let audio: (wav: Data, cut: Bool)
            do {
                audio = try await Task.detached { try uploadWAV(url) }.value
            } catch {
                problems.append("Vocula cannot read the audio in \(name).")
                continue
            }
            var sent = false
            await run {
                // "" lets the speech model find the language; without it the engine needs to be told.
                let detect = language == Language.auto
                let code = detect ? (speechReady ? "" : Language.device(among: languages)) : language
                let result = try await engine.upload(voice: id, wav: audio.wav, language: code, name: name)
                sent = true
                added += result.added
                for part in result.leftOut { leftOut[part.reason, default: 0] += part.count }
                words = words && result.words
                voices = try await engine.voices()
            }
            if !sent { break }  // The reason is already on screen.
            if audio.cut { problems.append("Only the first 5 minutes of \(name) were used.") }
        }
        var summary = [added == 1 ? "Added 1 take." : "Added \(added) takes."]
        for (reason, count) in leftOut.sorted(by: { $0.key < $1.key }) {
            let short = reason.split(separator: ".").first.map(String.init) ?? reason
            summary.append("Left out \(count): \(short.lowercased()).")
        }
        if added > 0 {
            summary.append(
                words ? "Check their words: a wrong one is copied into the voice."
                    : "Their words were not written down; that needs the speech model on the Mac.")
        }
        let new = voices.first { $0.id == id }?.takes.map(\.id).filter { !before.contains($0) } ?? []
        if standalone { summary = [added == 1 ? "Saved 1 file on this device." : "Saved \(added) files on this device."] }
        uploadNote = UploadNote(voice: id, text: (summary + problems).joined(separator: " "), takes: new)
    }

    func removeUploaded() async {
        guard let note = uploadNote else { return }
        await run {
            for take in note.takes { _ = try await engine.deleteTake(voice: note.voice, take: take) }
            uploadNote = nil
        }
        await run { voices = try await engine.voices() }
    }

    func saveWords() async {
        guard let id = selection, let editing else { return }
        await run {
            _ = try await engine.setWords(voice: id, take: editing.take, words: editing.words)
            self.editing = nil
            voices = try await engine.voices()
        }
    }

    /// Load a take's line again; the old take is removed once a clean new one arrives.
    func redo(_ take: Take) {
        guard languages.contains(take.language) else {
            replacing = nil
            let name = selectedModel?.label ?? "This model"
            note = "\(name) cannot speak \(Language.name(take.language)). Choose another model to record it again."
            return
        }
        choose(language: take.language)
        if let index = lines.firstIndex(of: take.transcript) {
            lineIndex = index
        } else if !lines.isEmpty {
            // Reading a different line must not delete this one.
            replacing = nil
            recorderFor = selection
            note = "That recording has other words. Record a new one, then delete the old one."
            return
        }
        replacing = take.id
        recorderFor = selection
        heard = ""
        note = lines.isEmpty ? "Record it again to replace that take." : "Read the text again to replace that take."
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

    /// Show a take's measures, or hide them again.
    func inspect(_ take: Take) { inspecting = inspecting == take.id ? nil : take.id }

    func draw(_ takes: [Take]) async {
        for take in takes where takePeaks[take.id] == nil {
            guard let file = try? await engine.file(take.path) else { continue }
            let peaks: [Float] = await Task.detached {
                guard let clip = try? Player.load(file) else { return [] }
                return Player.peaks(clip, count: 80)
            }.value
            takePeaks[take.id] = peaks
        }
    }

    func follow(_ step: NextStep) {
        switch step {
        case .write(let take):
            editing = (take, "")
        case .again(let id):
            if let take = voice?.takes.first(where: { $0.id == id }) { redo(take) }
        case .hear where !standalone:
            hearTest()
        default:
            startRecording()
        }
    }

    /// Nothing is played over a comparison, a recording or a dictation.
    var mayHear: Bool { comparison?.round == nil && !recording && !finishingDictation }

    func playTake(_ path: String) {
        guard mayHear else { return }
        player.stop()
        clearPlaying()
        let request = playRequest
        Task {
            await run {
                let clip = try Player.load(try await engine.file(path))
                // A comparison or a recording may have begun while the file came.
                guard request == playRequest, mayHear else { return }
                player.enqueue(clip) {}
            }
        }
    }

    func replay(_ turn: Turn) {
        player.stop()
        clearPlaying()
        guard let index = turns.firstIndex(where: { $0.id == turn.id }) else { return }
        shown = turn.id
        #if os(iOS)
        if turns[index].clips.isEmpty { turns[index].clips = (try? store.sounds(of: turn)) ?? [] }
        #endif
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
        playRequest += 1  // An effect still being made must no longer start playing.
        for index in turns.indices { turns[index].playing = nil }
        comparison?.round?.playing = nil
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
        spoken = Lines.test[language] != nil ? language : "en"
        text = Lines.test[spoken ?? "en"] ?? ""
        send()
        text = draft
    }

    func send() {
        let request = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !request.isEmpty, make(request, in: textLanguage) != nil else { return }  // Or the words stay in the box.
        spoken = nil
        text = ""
    }

    /// Starts a clip, unless one is under way. `other` is a model to use instead of the voice's own.
    private func make(_ request: String, in language: String, with other: String? = nil) -> UUID? {
        // A comparison in its round is heard by itself: nothing else is made or played over it.
        guard comparison?.round == nil, !generating, !recording, !finishingDictation, let speaker, speaker.ready else { return nil }
        #if os(iOS)
        guard unlock.allowsClip() else {
            offerUnlock()
            return nil
        }
        #endif
        generating = true
        stopPlaying()
        var turn = Turn(voiceID: speaker.id, voiceName: speaker.name, text: request)
        turn.effect = effect
        turn.model = other ?? catalogue?.speaker(for: speaker)?.id
        turn.takes = speaker.takes.map(\.id)
        turn.playing = effect == .normal ? 0 : nil  // An effect is added to the finished clip.
        turns.append(turn)
        shown = turn.id
        job = turn.id.uuidString
        let quiet = playRequest
        generation = Task {
            await generate(turn.id, voice: speaker.id, text: request, language: language, with: other)
            let made = turns.first { $0.id == turn.id }
            if made?.effect != .normal, made?.file != nil, playRequest == quiet { await playEffect(turn.id) }
        }
        return turn.id
    }

    private func generate(_ id: UUID, voice: String, text: String, language: String, with other: String?) async {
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
            try await bring(other, for: voice)
            #endif
            try await engine.speak(
                voice: voice, text: text, language: language, style: takesStyle && other == nil ? style : "",
                model: other, job: id.uuidString
            ) { event in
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
        #if os(iOS)
        // Stopped, or the Mac went away: what was said until then is a clip too.
        if let turn = turns.first(where: { $0.id == id }), turn.file == nil, !turn.clips.isEmpty {
            update(id) {
                $0.stopped = $0.total == 0 || $0.clips.count < $0.total
                $0.duration = turn.clips.reduce(0) { $0 + Double($1.frameLength) / $1.format.sampleRate }
            }
            keep(id)
        }
        #endif
        poll.cancel()
        progress = nil
        generating = false
    }

    private func apply(_ event: SpeechEvent, to id: UUID) async throws {
        switch event.event {
        case "audio":
            guard let path = event.path, let sentence = event.text, let index = event.index else { return }
            let clip = try Player.load(try await engine.file(path))
            #if os(iOS)
            Engine.forget(path)
            // Once something can be heard, so a clip that fails costs nothing.
            if turns.first(where: { $0.id == id })?.clips.isEmpty == true { unlock.spend() }
            #endif
            update(id) { turn in
                turn.sentences.append(sentence)
                turn.clips.append(clip)
                turn.marks.append(event.marks ?? [])
                turn.peaks += Player.peaks(clip, count: max(6, Int(Double(clip.frameLength) / clip.format.sampleRate * 12)))
                turn.total = event.total ?? turn.total
            }
            // Keep playing along unless the listener pressed stop or started something else.
            if turns.first(where: { $0.id == id })?.playing != nil { queue(clip, sentence: index, turn: id) }
        case "done":
            var file: URL?
            if let path = event.path { file = try await engine.file(path) }
            if let said = event.note { note = said }
            update(id) { turn in
                turn.file = file
                turn.duration = event.duration
                turn.finished = true
            }
            keep(id)
        default:
            update(id) { $0.error = event.error ?? "Generation failed." }
        }
    }

    /// Save a finished clip, or its new effect. It stays on screen if it cannot be saved.
    private func keep(_ id: UUID) {
        #if os(iOS)
        guard let turn = turns.first(where: { $0.id == id }) else { return }
        do {
            let file = try store.keep(turn)
            update(id) { $0.file = file }
            // The store's own copy is the only one left, so that deleting the clip deletes its sound.
            if let made = turn.file { Engine.forget(made.path) }
            Standalone.forget(job: id.uuidString)
        } catch {
            update(id) { $0.error = "This clip could not be kept. Share it before you close Vocula." }
        }
        #endif
    }

    /// Take a clip off the list, and its sound off this device.
    func delete(_ turn: Turn) {
        if turn.playing != nil { stopPlaying() }
        turns.removeAll { $0.id == turn.id }
        #if os(iOS)
        store.delete(turn.id)
        #endif
    }

    #if os(iOS)
    /// Every clip of the voices that `gone` names.
    private func deleteClips(where gone: (Turn) -> Bool) {
        for turn in turns where gone(turn) { store.delete(turn.id) }
        turns.removeAll(where: gone)
    }
    #endif

    private func update(_ id: UUID, _ change: (inout Turn) -> Void) {
        if let index = turns.firstIndex(where: { $0.id == id }) { change(&turns[index]) }
    }

    #if DEBUG
    /// A clip made without the engine, for pictures of the app.
    func rehearse(_ text: String) async {
        guard let voice else { return }
        var turn = Turn(voiceID: voice.id, voiceName: voice.name, text: text)
        turn.playing = 0
        turns.append(turn)
        shown = turn.id
        let id = turn.id
        let stage = Standalone(folder: FileManager.default.temporaryDirectory.appendingPathComponent("vocula-rehearsal"))
        try? await stage.speak(text: text, language: "en", job: id.uuidString) { try await self.apply($0, to: id) }
        update(id) { $0.finished = true }
    }

    /// A voice as a Mac describes it, with a recording of every kind, for pictures of the app.
    func rehearseRecordings() {
        func take(_ id: String, _ words: String, _ language: String, _ seconds: Double, _ noise: Double, _ issue: String? = nil) -> Take {
            takePeaks[id] = (0..<80).map { Float(0.3 + 0.7 * abs(sin(Double($0) * 0.37 + seconds) * cos(Double($0) * 0.11))) }
            return Take(
                id: id, transcript: words, language: language, path: "/\(id).wav",
                quality: Quality(seconds: seconds, issue: issue, levelDb: -21, snrDb: noise, clipped: 0))
        }
        engine = Engine()
        voices = [Voice(
            id: "stage", name: "My voice",
            takes: [
                take("short", "Please call me when", "en", 1.6, 34, "Too short. Read the whole line."),
                take("other", "Ngày mai trời có mưa không, mình nhớ mang ô nhé.", "vi", 3.3, 35),
                take("first", "So that was the first draft, and honestly I liked it.", "en", 5.2, 36),
                take("second", "The kettle clicked off just as the rain began.", "en", 4.1, 33),
                take("noisy", "Turn left at the bakery, then keep the river on your right.", "en", 4.6, 27),
            ],
            cleanSeconds: 17.2, ready: true, reference: ["en": ["first", "second", "noisy"]], minSeconds: 5, bestSeconds: 12)]
        selection = "stage"
        choose(language: "en")
        inspecting = "noisy"
        tab = .teach
    }

    /// A made-up catalogue in place of the engine's, and a second voice, for pictures of the app.
    func rehearse(_ catalogue: Catalogue) {
        staged = true
        self.catalogue = catalogue
        voices.append(Voice(
            id: "mai", name: "Mai", takes: [], cleanSeconds: 9, ready: true, reference: [:], model: "voxcpm2-8bit"))
    }

    #if os(iOS)
    /// The Mac whose models are on the page went to sleep.
    func rehearseAway() {
        use(Engine.current(nil))
        away = true
    }
    #endif

    func rehearseComparison(_ screen: String) {
        rehearseRecordings()
        rehearse(.usual(here: screen == "compare-few" ? 1 : 3))
        openModels()
        beginComparison()
        guard let catalogue, !["compare", "compare-few"].contains(screen) else { return }
        comparison?.round = .rehearsed(screen, catalogue)
        picks["stage"] = ["voxcpm2-8bit": 2, "chatterbox": 1]
    }
    #endif

    /// What the engine is doing, while a clip is being made.
    var stage: String {
        if standalone { return "Speaking…" }  // There is no engine to wait for.
        #if os(macOS)
        if let awaited {
            return catalogue?.build(awaited.build)?.state == "checking" ? "Checking the files…" : "Waiting for the other download…"
        }
        #endif
        switch progress?.stage {
        case "loading": return "Loading the model…"
        case "speaking": return "Speaking sentence \((progress?.done ?? 0) + 1) of \(progress?.total ?? 1)…"
        default: return "Waiting for the engine…"
        }
    }

    func cancel() async {
        stopPlaying()
        #if os(macOS)
        if let awaited {  // The clip has not begun.
            self.awaited = nil
            if awaited.ours { await stopModel(awaited.build) }
            return
        }
        #endif
        guard let job else { return }
        await run { try await engine.cancel(job: job) }
    }

    // MARK: Compare

    /// There is a model to compare others with, and a voice for them.
    var offersComparison: Bool { !standalone && voice?.ready == true && catalogue?.speakers.isEmpty == false }

    var contest: (models: [Build], out: [(build: Build, why: String)]) {
        guard let voice, let catalogue else { return ([], []) }
        return catalogue.contest(for: voice, in: comparedLanguage)
    }

    /// The language of the sentence, among those that two models speak.
    var comparedLanguage: String {
        let codes = catalogue?.compared ?? []
        let usual = [voice?.language, heardIn, "en"].compactMap { $0 }.first(where: codes.contains)
        return [comparison?.spoken, Language.detect(comparison?.text ?? "", among: codes)].compactMap { $0 }.first(where: codes.contains)
            ?? usual ?? codes.min() ?? heardIn
    }

    private var sentence: String { comparison?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
    var canCompare: Bool { !sentence.isEmpty && !generating && !recording && !finishingDictation && contest.models.count > 1 }

    /// Opens the page, or takes another sentence.
    func beginComparison() {
        stopRecording()
        stopPlaying()
        let spoken = comparison?.spoken
        comparison = Comparison(text: "", spoken: spoken)
        changeSentence()
        #if os(iOS)
        if !comparing { push(.compare) }
        #endif
    }

    /// Back to the list of models.
    func leaveComparison() {
        #if os(macOS)
        endComparison()
        #else  // Its page ends it, once it is out of sight.
        menuPath.removeAll { $0 == .models(.compare) }
        modelsPath.removeAll { $0 == .compare }
        #endif
    }

    func endComparison() {
        guard let round = comparison?.round else {
            comparison = nil
            return
        }
        stopPlaying()
        comparison = nil
        if round.phase == .making { Task { await cancel() } }
    }

    func changeSentence() {
        let said = (voice?.takes.map(\.transcript) ?? []) + [sentence]
        // Worked out first: the language depends on the comparison, which can't be read while it changes.
        let next = Lines.sentence(in: comparedLanguage, unlike: said) ?? ""
        comparison?.text = next
    }

    /// Our own sentence changes with the language. What the person wrote stays.
    func compare(in language: String) {
        let ours = sentence.isEmpty || Lines.sentences.contains(sentence)
        comparison?.spoken = language
        if ours { changeSentence() }
    }

    /// Makes the clips, one after another.
    func compare() {
        guard canCompare, let voice else { return }
        #if os(iOS)
        guard unlock.allowsClip() else {
            offerUnlock()
            return
        }
        #endif
        let round = Round(sentence, by: contest.models), language = comparedLanguage
        generating = true
        stopPlaying()
        comparison?.round = round
        job = round.id.uuidString
        generation = Task { await make(round, for: voice, in: language) }
    }

    private func make(_ round: Round, for voice: Voice, in language: String) async {
        let mac = engine.pairing
        do {
            try await engine.start()
            let take = voice.heard(in: language).first ?? voice.takes.first { $0.quality.issue == nil }
            if let take, let real = try? await sound(take.path) { change(round) { $0.real = real } }
            try await engine.compare(
                voice: voice.id, text: round.text, language: language, models: round.clips.map(\.build.id), job: round.id.uuidString
            ) { event in
                guard event.event == "clip", let index = event.index else { return change(round) { $0.problem = event.error } }
                guard let path = event.path else { return change(round) { $0.take(.failed(event.error ?? ""), at: index) } }
                let clip = try await sound(path)
                #if os(iOS)
                Engine.forget(path)
                // One comparison is one clip, and costs nothing until something can be heard.
                if comparison?.round?.id == round.id, comparison?.round?.made.isEmpty == true { unlock.spend() }
                #endif
                change(round) { $0.take(.made(clip, seconds: event.took ?? 0), at: index) }
            }
        } catch is CancellationError {  // Another engine is used now.
        } catch {
            if engine.pairing == mac { report(error) }
        }
        change(round) { $0.end() }
        generating = false
    }

    /// A clip as loud as the others.
    private func sound(_ path: String) async throws -> Turn {
        let clip = try Player.load(try await engine.file(path))
        clip.even()
        return Turn(sound: clip)
    }

    /// Nothing happens to a round that was left.
    private func change(_ round: Round, _ change: (inout Round) -> Void) {
        guard var now = comparison?.round, now.id == round.id else { return }
        change(&now)
        comparison?.round = now
    }

    /// Plays one clip of the round, or stops it.
    func hear(_ id: String) {
        let playing = comparison?.round?.playing == id
        stopPlaying()
        guard !playing, let round = comparison?.round, let clip = round.sound(id)?.clips.first else { return }
        change(round) { $0.playing = id }
        player.enqueue(clip) { [weak self] in self?.change(round) { $0.playing = nil } }
    }

    func pick(_ pick: Round.Pick) { comparison?.round?.choose(pick) }

    func showNames() {
        guard let voice, let round = comparison?.round, round.canShow else { return }
        comparison?.round?.show()
        if case .one = round.pick, let winner = comparison?.round?.winner {
            picks[voice.id, default: [:]][winner.build.id, default: 0] += 1
        }
        if let title = comparison?.round?.title { AccessibilityNotification.Announcement(title).post() }
    }

    /// The picks for a voice, by the names of the models.
    func named(picks voice: String) -> [String: Int] {
        Dictionary((picks[voice] ?? [:]).map { (catalogue?.build($0)?.name ?? $0, $1) }, uniquingKeysWith: +)
    }

    /// The clip on screen, and the others, newest first.
    var onStage: Turn? { thread.first { $0.id == shown } }
    var earlier: [Turn] { thread.filter { $0.id != onStage?.id }.reversed() }

    /// Put a clip's words back in the box, to change them and speak again.
    func edit(_ turn: Turn) {
        stopPlaying()
        text = turn.text
    }

    /// Opens the chosen voice's recordings.
    func addAudio() {
        creating = false
        tab = .teach
        browsing = false
        #if os(iOS)
        showingMenu = false
        #endif
    }

    /// Go on with the first recording of a new voice: it is made only now, after the person said whose it is.
    func confirmed(_ next: @escaping () -> Void) {
        guard creating else { return next() }
        Task {
            await createVoice()
            if !creating { next() }
        }
    }

    /// Never offered over text the person wrote.
    var canSurprise: Bool {
        Lines.surprise[language] != nil && (text.isEmpty || Lines.surprise.values.joined().contains(text))
    }

    /// A few lines to try on the empty screen.
    var suggestions: [String] { Array((Lines.surprise[language] ?? Lines.surprise["en"]!).prefix(3)) }

    func say(_ line: String) {
        spoken = nil
        text = line
        send()
    }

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
        keep(id)
        if let turn = turns.first(where: { $0.id == id }) { play(turn) }
    }

    private func playEffect(_ id: UUID) async {
        stopPlaying()
        shown = id
        let request = playRequest
        guard let url = await render(id, as: .wav), request == playRequest, let clip = try? Player.load(url)
        else { return }
        try? FileManager.default.removeItem(at: url)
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

    // MARK: Models

    /// The list of models, or the page of one: in the window of a Mac or iPad, and in Settings on an iPhone.
    func openModels(_ id: String? = nil) {
        stopRecording()
        note = nil
        #if os(macOS)
        browsing = true
        listing = id
        #else
        size = nil
        if wide {
            modelsPath = []
            browsing = true
        } else {
            menuPath = [.models(.list)]
            showingMenu = true
        }
        if let id { push(.one(id)) }
        #endif
    }

    func open(_ listing: Listing) {
        note = nil
        #if os(macOS)
        self.listing = listing.id
        #else
        size = nil
        push(.one(listing.id))
        #endif
    }

    private func take(_ new: Catalogue) {
        #if DEBUG
        if staged { return }
        #endif
        #if os(macOS)
        for old in catalogue?.builds ?? [] where old.busy && new.build(old.id)?.newest == true { arrived.insert(old.id) }
        #else
        let new = new.forSale(voices)
        #endif
        let coming = new.builds.first { $0.state == "downloading" }
        if coming?.id != pace?.build { pace = coming.map { ($0.id, Date(), $0.done) } }
        catalogue = new
        #if os(macOS)
        updates.learn(new)
        #endif
    }

    /// As the page opens. Only the Mac looks for a newer list, and a phone sees what the Mac has.
    func refreshModels() async {
        #if os(macOS)
        await run {
            try await engine.start()
            take(try await engine.catalogue(fresh: true))
        }
        #else
        if !standalone { await run(reloadModels) }
        #endif
    }

    /// Follows the downloads while the page is open. One can be started or end elsewhere.
    func watchModels() async {
        while !Task.isCancelled, !standalone, catalogue?.busy == true {
            try? await Task.sleep(for: .seconds(1))
            if let now = try? await engine.catalogue() { take(now) }
        }
    }

    /// "about 4 minutes left", for the download under way.
    func left(of build: Build) -> String {
        guard let pace, pace.build == build.id else { return "" }
        return timeLeft(from: pace.from, to: build.done, of: build.bytes, in: Date().timeIntervalSince(pace.since))
    }

    /// A voice may speak with another model now: after a removal, or because of somebody at the Mac.
    private func reloadModels() async throws {
        #if DEBUG
        if staged { return }
        #endif
        voices = try await engine.voices()
        learn(try await engine.models())
        take(try await engine.catalogue())
        speechModel = try await engine.speechModel()
    }

    /// Says a test sentence with a model, for the voice on the page, without choosing it.
    func hear(_ build: Build, of listing: Listing) {
        let wishes = [heardIn, voice?.language ?? "en", "en"] + listing.languages.sorted()
        guard let code = wishes.first(where: { listing.languages.contains($0) && Lines.test[$0] != nil }),
              let clip = make(Lines.test[code] ?? "", in: code, with: build.id)
        else { return }
        tried = (build.id, clip)
    }

    #if os(macOS)
    func open(_ voice: Voice) {
        stopRecording()  // It belongs to the voice on the page.
        selection = voice.id
        if creating { tab = .speak }  // Away from the page of a voice that is not made.
        creating = false
        browsing = false
        note = nil
    }

    /// Whether there is a network to get models from.
    func watchNetwork() async {
        let monitor = NWPathMonitor()
        let states = AsyncStream<Bool> { next in
            monitor.pathUpdateHandler = { next.yield($0.status == .satisfied) }
            next.onTermination = { _ in monitor.cancel() }
            monitor.start(queue: .main)
        }
        for await now in states { online = now }
    }

    func getModel(_ id: String) async {
        freed = nil
        await run { take(try await engine.getModel(id)) }
    }

    func stopModel(_ id: String) async { await run { take(try await engine.stopModel(id)) } }

    func removeModel(_ id: String) async {
        await run {
            let gone = try await engine.removeModel(id)
            freed = gone.freed
            try await reloadModels()
            if let problem = gone.error { throw EngineError(problem) }
        }
    }

    func beginCleanUp() {
        leftovers = [:]
        cleaning = catalogue?.unneeded(voices)
    }

    /// Removes what is ticked, one by one. What cannot be removed stays in the list, with the reason.
    func cleanUp() async {
        guard let ticked = cleaning, !removing else { return }
        removing = true
        defer { removing = false }
        leftovers = [:]
        var total = 0.0
        for row in catalogue?.downloads ?? [] where ticked.contains(row.id) {
            do {
                let gone = try await engine.removeModel(row.model, kind: row.kind)
                total += gone.freed
                if let problem = gone.error { leftovers[row.model] = problem }
            } catch {
                leftovers[row.model] = error.localizedDescription
            }
        }
        freed = total
        await run { try await reloadModels() }
        cleaning = leftovers.isEmpty ? nil : catalogue?.left(of: ticked) { leftovers[$0] != nil }
    }

    /// The model a clip needs, if it is not here: speaking on the Mac gets it, and the clip waits.
    private func bring(_ other: String?, for id: String) async throws {
        take(try await engine.catalogue())
        guard let catalogue, let voice = voices.first(where: { $0.id == id }),
              let build = other.map(catalogue.build) ?? catalogue.speaker(for: voice), !build.installed
        else { return }
        awaited = (build.id, !build.busy)
        defer { awaited = nil }
        if !build.busy { take(try await engine.getModel(build.id)) }
        while awaited != nil, let now = self.catalogue?.build(build.id), !now.installed {
            guard now.busy else { throw EngineError(now.error ?? "The download was stopped.") }
            try await Task.sleep(for: .seconds(1))
            take(try await engine.catalogue())
        }
        if awaited == nil { throw CancellationError() }
    }

    /// The download that a clip waits for.
    var download: (done: Double, size: Double, left: String)? {
        guard let awaited, let build = catalogue?.build(awaited.build), build.state == "downloading" else { return nil }
        return (build.done / 1e9, build.bytes / 1e9, left(of: build))
    }

    func showSettings() async {
        sharing = nil  // Never a code from before the engine was started again.
        showingSettings = true
        await run { sharing = try await engine.sharing() }
    }

    /// For the clip on screen, and the next ones.
    func choose(_ effect: VoiceEffect) {
        self.effect = effect
        if let turn = onStage, turn.file != nil { choose(effect, for: turn.id) }
    }

    func chooseDataFolder() {
        DataFolder.choose()
        Task { await load() }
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
    private var comparing: Bool { menuPath.contains(.models(.compare)) || modelsPath.contains(.compare) }

    /// Goes on from the list of models, where that is open.
    func push(_ page: ModelsPage) {
        if showingMenu { menuPath.append(.models(page)) } else { modelsPath.append(page) }
    }

    /// The Compare page is out of sight: left, or under the page that sells more clips.
    func comparisonHidden() {
        if !comparing { endComparison() }
    }

    /// Settings cannot have a second sheet over it, so there it is a page.
    private func offerUnlock() {
        if showingMenu { menuPath.append(.unlock) } else { showingUnlock = true }
    }

    func showSettings() {
        menuPath = []
        showingMenu = true
    }

    /// Opens Settings at the page about the Mac. From the models, one comes back to them.
    func showMac() {
        menuPath = [menuPath.first == .models(.list) ? .models(.list) : .advanced, .mac]
        showingMenu = true
    }

    /// Without a Mac a recorded voice cannot speak, so choosing one opens its recordings.
    func open(_ voice: Voice) {
        selection = voice.id
        creating = false
        browsing = false
        if !standalone { UserDefaults.standard.set(voice.id, forKey: "voice") }
        tab = standalone ? .teach : .speak
        showingMenu = false
    }

    /// A link the Camera app handed over.
    func open(_ link: String) {
        offerPairing(link)
        if offer == nil { showMac() }  // Where the problem is shown.
    }

    func offerPairing(_ text: String) {
        offer = Pairing(link: text)
        linkProblem = offer == nil ? "That is not a Vocula pairing link." : nil
    }

    func acceptPairing() {
        guard let mac = offer else { return }
        offer = nil  // Or the screen under the menu would ask again.
        showingMenu = false
        Task {
            stopRecording()
            while finishing { try? await Task.sleep(for: .milliseconds(50)) }  // It belongs to a voice here.
            guard switchMac(mac) else { return }
            browsing = false
            tab = .speak  // To hear a voice from the Mac, which is what pairing is for.
            newlyPaired = true
            await load()
        }
    }

    func unpair() {
        guard switchMac(nil) else { return }
        Task { await load() }
    }

    /// Keep the pairing, and choose whether to work with it.
    func setUsesMac(_ on: Bool) {
        usesMac = on
        UserDefaults.standard.set(on, forKey: "usesMac")
        if !on { use(Engine.current(nil)) }
        Task { await load() }
    }

    /// In the middle of something that belongs to the engine in use. A recording can begin and end while a Mac is asked.
    private var occupied: Bool { generating || recording || finishing || sending || pending != nil }

    /// Try a Mac that was away or switched off, without giving up what is on screen until it answers.
    private func lookForMac(_ pairing: Pairing) async {
        guard !occupied else { return }
        let mac = Engine.current(pairing)
        do {
            _ = try await mac.health()
        } catch let error as URLError where error.code != .cancelled {
            away = true
            return mac.close()
        } catch {}  // It answered and refused, which `load` reports.
        guard usesMac, self.pairing == pairing, !occupied else { return mac.close() }
        use(mac)
    }

    /// Work with another engine: the Mac, or this device. What was heard stays on screen.
    private func use(_ next: Engine) {
        try? keepTakes(in: Standalone())  // One that fails stays, and the app offers to save it again.
        stopPlaying()
        generation?.cancel()  // Before closing: a closed connection must not be used again.
        leaveComparison()
        comparison = nil
        engine.close()
        engine = next
        away = false
        voices = []
        models = []
        selection = nil
        speechModel = nil
        uploadNote = nil
        editing = nil
        recorderFor = nil
        creating = false
        takesHere = 0
        offersMove = false
        note = nil
        error = nil
        unreachable = false
        unpaired = false
    }

    /// "1 recording" or "4 recordings", for the offers to move them.
    var recordingsHere: String { takesHere == 1 ? "1 recording" : "\(takesHere) recordings" }

    /// Hand the recordings made on this device to the paired Mac. Each one is deleted here only
    /// after the Mac has it, so an interruption loses nothing and the rest can be sent again.
    func moveTakes() async {
        guard !movingTakes, !standalone else { return }
        movingTakes = true
        defer { movingTakes = false }
        let mac = engine
        await run {
            let here = Standalone()
            for voice in try here.voices() where !voice.takes.isEmpty {
                let known = try await mac.voices()
                let target: Voice
                if let own = known.first(where: { $0.id == voice.id }) {
                    target = own  // Recorded for this voice while the Mac was going away.
                } else {
                    // The Mac refuses a name it has, and the voice behind it may be another person's.
                    let names = Set(known.map { $0.name.lowercased() })
                    let name = ([voice.name] + (2...99).map { "\(voice.name) \($0)" })
                        .first { !names.contains($0.lowercased()) } ?? voice.name
                    target = try await mac.createVoice(name: name)
                }
                voices = try await mac.voices()
                selection = target.id
                for take in voice.takes {
                    let wav = try Data(contentsOf: URL(fileURLWithPath: take.path))
                    let short = take.quality.seconds <= 60  // The longest the engine takes as one.
                    var moved = false
                    if !short || take.transcript.isEmpty {  // Cut into takes, with their words if the Mac can listen.
                        moved = try await mac.upload(
                            voice: target.id, wav: wav, language: take.language, name: take.source ?? "").added > 0
                    }
                    if !moved, short {
                        _ = try await mac.addTake(
                            voice: target.id, wav: wav, transcript: take.transcript, language: take.language)
                        moved = true
                    }
                    guard moved else { continue }  // Kept here: the Mac used none of it.
                    _ = try here.deleteTake(voice: voice.id, take: take.id)
                    takesHere -= 1
                }
                if try here.voices().first(where: { $0.id == voice.id })?.takes.isEmpty == true {
                    try here.deleteVoice(voice.id)
                }
            }
            offersMove = false
            voices = try await mac.voices()
        }
    }

    /// Clips go with the Mac that made them. The same Mac can be paired again, and has the same certificate.
    func losesClips(to new: Pairing?) -> Bool {
        pairing != nil && new?.cert != pairing?.cert && turns.contains { $0.voiceID != Voice.builtIn.id }
    }

    /// False if a recording only this app holds could not be saved first.
    private func switchMac(_ new: Pairing?) -> Bool {
        do {
            try keepTakes(in: Standalone())
        } catch {
            self.error = error.localizedDescription
            return false
        }
        if losesClips(to: new) { deleteClips { $0.voiceID != Voice.builtIn.id } }
        use(Engine.current(new))
        catalogue = nil  // Kept until here, as the last that is known of a Mac that is away.
        Standalone.clearClips()
        Pairing.save(new)
        Engine.clearCache()
        try? FileManager.default.removeItem(at: exportFolder)
        pairing = new
        usesMac = true
        UserDefaults.standard.removeObject(forKey: "usesMac")
        UserDefaults.standard.removeObject(forKey: "voice")
        offer = nil
        linkProblem = nil
        return true
    }

    func openSettings() {
        UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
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

/// "about 4 minutes left", or nothing until the speed is known.
func timeLeft(from: Double, to done: Double, of size: Double, in seconds: Double) -> String {
    guard seconds > 4, done > from, size > done else { return "" }
    let left = (size - done) / (done - from) * seconds
    return left < 60 ? "less than a minute left" : left < 90 ? "about a minute left"
        : left < 5400 ? "about \(Int((left / 60).rounded())) minutes left" : "about \(Int((left / 3600).rounded())) hours left"
}
