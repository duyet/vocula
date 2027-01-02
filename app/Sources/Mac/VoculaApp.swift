import SwiftUI

@main
struct VoculaApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate

    var body: some Scene {
        Window("Vocula", id: "main") {
            RootView(model: delegate.model)
                .frame(minWidth: 680, minHeight: 500)
        }
        .windowResizability(.contentMinSize)
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 900, height: 620)
        .commands {
            CommandGroup(replacing: .appSettings) { SettingsButton(model: delegate.model).keyboardShortcut(",") }
        }
        // The app goes on with its window closed, for the hot key.
        MenuBarExtra {
            OpenButton()
            SettingsButton(model: delegate.model)
            Divider()
            Text("Hold ⌃⌥R to record from any app")
            Divider()
            Button("Quit Vocula") { NSApp.terminate(nil) }
        } label: {
            Image(nsImage: ForkMark.menuIcon).accessibilityLabel("Vocula")
        }
    }
}

private struct OpenButton: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open Vocula") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

private struct SettingsButton: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Settings…") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
            Task { await model.showSettings() }
        }
        .disabled(model.setup != nil)  // There is no engine to set up anything in yet.
    }
}

extension ForkMark {
    /// The mark at rest, in the colour of the menu bar.
    static let menuIcon: NSImage = {
        let parts: [(CGPath, CGFloat)] = [
            (prongs(0).cgPath, 88), (stem.cgPath, 88), (bar(262).cgPath, 60), (bar(762).cgPath, 60),
        ]
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.translateBy(x: 9, y: 9)
            context.scaleBy(x: 0.027, y: 0.027)
            context.translateBy(x: -512, y: -514)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            for (path, width) in parts {
                context.setLineWidth(width)
                context.addPath(path)
                context.strokePath()
            }
            return true
        }
        image.isTemplate = true
        return image
    }()
}

@MainActor
final class Delegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private let panel = RecordPanel()
    private var hotKey: HotKey?
    /// The recording under way was started by the key, so letting go ends it.
    private var held = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        hotKey = HotKey(
            onPress: { [weak self] in
                MainActor.assumeIsolated {
                    // Never instead of a recording started by hand, or for another voice than the page shows.
                    guard let self, self.model.voice != nil, !self.model.creating, !self.model.recording else { return }
                    self.model.addAudio()  // Where a free take is checked before saving.
                    self.model.startRecording(held: true)
                    self.held = self.model.recording
                    if self.held { self.panel.show(self.model) }
                }
            },
            onRelease: { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.held else { return }
                    self.held = false
                    self.model.stopRecording()
                    self.panel.hide()
                    if self.model.lines.isEmpty { NSApp.activate(ignoringOtherApps: true) }
                }
            })
        #if DEBUG
        if let screen = UserDefaults.standard.string(forKey: "show") { model.show(screen) }
        #endif
    }

    // Stay alive with the window closed so the hot key keeps working.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

#if DEBUG
extension Build {
    fileprivate init(
        _ id: String, _ label: String, _ name: String, gb: Double, done: Double = 0, state: String = "missing",
        installed: Bool = false, newest: Bool? = nil, standard: Bool = false, error: String? = nil, lack: Lack? = nil,
        memory: Double? = nil, pace: Double? = nil, measured: [Finding] = []
    ) {
        self.init(
            id: id, label: label, name: name, default: standard, bytes: gb * 1e9, state: installed ? "ready" : state,
            installed: installed, newest: newest ?? installed, left: gb * 1e9, done: done * 1e9, error: error, lack: lack,
            pace: pace, memoryGb: Memory(mac: memory), measured: measured)
    }
}

extension Catalogue {
    /// Three models in the words of the registry: one in use, one unused and one to get.
    fileprivate static func usual(empty: Bool) -> Catalogue {
        func finding(_ metric: String, value: Double? = nil, from: Double? = nil, to: Double? = nil) -> Build.Finding {
            .init(
                metric: metric, method: "likeness-1", language: "en", value: value, from: from, to: to, speakers: 4, clips: 8,
                device: "Apple M2, 16 GB", date: "2027-01-02")
        }
        func row(_ model: String, _ kind: String, _ name: String, _ gb: Double, listens: Bool = false) -> Stored {
            Stored(
                model: model, kind: kind, name: name, listens: listens, bytes: gb * 1e9, frees: gb * 1e9, shared: false,
                used: Date().timeIntervalSince1970 - 6 * 86400)
        }
        return Catalogue(
            free: 41e9, methods: ["likeness-1": Method(samePerson: [0.65, 0.86], otherPeople: [0.06, 0.15])],
            models: [
                Listing(
                    id: "voxcpm2", name: "VoxCPM2", maker: "OpenBMB", released: "2026-04-03",
                    summary: "Speaks Vietnamese, English and 28 more languages, and can follow a style.",
                    goodFor: ["Vietnamese and English", "Styles, such as calm or whispering"],
                    notGoodFor: [
                        "Macs with less than 16 GB of memory", "Live conversation: on an M2 it is slower than speech",
                        "Sounding most like you while a style is on",
                    ],
                    languages: Language.regions.keys + ["km", "lo", "my", "sw", "tl"], licence: .init(id: "Apache-2.0", commercial: "yes"),
                    popularity: .init(downloads: 1_608_479, seen: "2027-01-02"),
                    reported: [
                        .init(metric: "likeness", language: "en", value: 72.7, by: "Open TTS Leaderboard", who: "others"),
                        .init(metric: "word_errors", language: "en", value: 2.65, by: "Open TTS Leaderboard", who: "others"),
                    ],
                    builds: [
                        Build(
                            "voxcpm2-8bit", "8-bit", "VoxCPM2 8-bit", gb: 3.2, installed: !empty, standard: true, memory: 16,
                            pace: empty ? nil : 1.7,
                            measured: [
                                finding("likeness", value: 0.76), finding("word_errors", value: 0),
                                finding("speed", from: 1.5, to: 2),
                            ]),
                        Build("voxcpm2-4bit", "4-bit", "VoxCPM2 4-bit", gb: 2.3),
                        Build("voxcpm2-bf16", "Full", "VoxCPM2 Full", gb: 5),
                    ]),
                Listing(
                    id: "qwen3-tts", name: "Qwen3-TTS 0.6B", maker: "Qwen", released: "2026-01-21",
                    summary: "Ten languages, English among them. No Vietnamese.",
                    goodFor: ["English and nine other languages"], notGoodFor: ["Vietnamese: it does not speak it"],
                    languages: ["de", "en", "es", "fr", "it", "ja", "ko", "pt", "ru", "zh"],
                    licence: .init(id: "Apache-2.0", commercial: "yes"),
                    popularity: .init(downloads: 1_140_273, seen: "2027-01-02"),
                    builds: [Build("qwen3-tts", "Full", "Qwen3-TTS 0.6B", gb: 2.5, installed: !empty)]),
                Listing(
                    id: "chatterbox", name: "Chatterbox", maker: "Resemble AI", released: "2025-04-24",
                    summary: "English only. Copies a voice from sound alone, without the words.",
                    goodFor: ["English", "Recordings without words"],
                    notGoodFor: ["Any other language", "Styles: Vocula cannot pass it one yet"],
                    languages: ["en"], licence: .init(id: "MIT", commercial: "yes"),
                    popularity: .init(downloads: 4_673_918, seen: "2027-01-02"),
                    builds: [Build("chatterbox", "Full", "Chatterbox", gb: 3.2)]),
            ],
            downloads: empty ? [] : [
                row("voxcpm2-8bit", "model", "VoxCPM2 8-bit", 3.2), row("qwen3-tts", "model", "Qwen3-TTS 0.6B", 2.5),
                row("whisper-large-v3-turbo", "model", "Speech model", 1.6, listens: true),
                row("chatterbox", "unfinished", "Chatterbox", 0.4),
            ])
    }

    /// One row for each state a model can be in.
    fileprivate static var everyState: Catalogue {
        func example(_ id: String, _ build: Build, commercial: String = "yes", withdrawn: String? = nil) -> Listing {
            Listing(
                id: id, name: "Example model", maker: "", released: "", summary: "", goodFor: [], notGoodFor: [],
                languages: ["en", "vi"], licence: .init(id: "", commercial: commercial),
                withdrawn: withdrawn.map { .init(reason: $0) }, builds: [build])
        }
        func lack(_ what: String, _ text: String) -> Build.Lack { .init(what: what, text: text) }
        return Catalogue(
            free: 1.1e9,
            models: [
                example("a", Build("a", "Full", "Example", gb: 2.5, done: 1.2, state: "downloading")),
                example("b", Build("b", "Full", "Example", gb: 2.5, state: "waiting")),
                example("c", Build("c", "Full", "Example", gb: 2.5, installed: true, newest: false)),
                example("d", Build("d", "Full", "Example", gb: 2.5, installed: true), withdrawn: "Its licence changed."),
                example("e", Build("e", "Full", "Example", gb: 2.5, done: 1.2, state: "stopped")),
                example("f", Build(
                    "f", "Full", "Example", gb: 2.5, state: "failed", error: "The connection was lost. Nothing is broken.")),
                example("g", Build("g", "Full", "Example", gb: 2.5, lack: lack("space", "Needs 2.5 GB, and 1.1 GB is free."))),
                example("h", Build(
                    "h", "Full", "Example", gb: 9, lack: lack("memory", "Needs a Mac with 32 GB of memory. This one has 16 GB."))),
                example("i", Build("i", "Full", "Example", gb: 2.5, lack: lack("vocula", "Needs Vocula 0.3.0 or newer."))),
                example("j", Build("j", "Full", "Example", gb: 2.5), commercial: "no"),
            ],
            downloads: [])
    }
}

extension AppModel {
    /// Opens a given screen for pictures: see screenshots-mac.sh.
    fileprivate func show(_ screen: String) {
        if UserDefaults.standard.bool(forKey: "dark") { NSApp.appearance = NSAppearance(named: .darkAqua) }
        Task {
            try? await Task.sleep(for: .seconds(4))
            switch screen {
            case "new": beginNewVoice()
            case "teach": addAudio()
            case "recordings": rehearseRecordings()
            case "read":
                addAudio()
                recorderFor = selection
            case "settings": await showSettings()
            case "update": updates.rehearse(.app("0.2.1"))
            case "update-model": updates.rehearse(.model(NewModel(id: "voxcpm2", name: "VoxCPM2", language: "vi")))
            case "models", "models-first", "models-states", "model", "model-unmeasured", "cleanup":
                rehearseRecordings()
                voices.append(Voice(
                    id: "mai", name: "Mai", takes: [], cleanSeconds: 9, ready: true, reference: [:], model: "voxcpm2-8bit"))
                rehearse(screen == "models-states" ? .everyState : .usual(empty: screen == "models-first"))
                openModels(screen == "model" ? "voxcpm2" : screen == "model-unmeasured" ? "chatterbox" : nil)
                if screen == "cleanup" { beginCleanUp() }
            case "options":
                text = "Most backups fail on the day you need them. Here is a small habit that fixes it."
                style = "Calm"
            case "playing":
                await rehearse("Most backups fail on the day you need them. Here is a small habit that fixes it. Once a month, pick one file and restore it somewhere new, and then open it to see that it is whole.")
            case "clip":
                await rehearse("The first clip, which is still here.")
                await rehearse("Good morning! This is Vocula.")
            default: break
            }
        }
    }
}
#endif
