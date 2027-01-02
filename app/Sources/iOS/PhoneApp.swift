import SwiftUI

@main
struct VoculaPhoneApp: App {
    @UIApplicationDelegateAdaptor(Delegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            PhoneRootView(model: delegate.model)
        }
    }
}

// The model lives here because the @State macro needs a full Xcode to type-check.
@MainActor
final class Delegate: NSObject, UIApplicationDelegate {
    let model = AppModel()

    func application(
        _ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        Standalone.clearClips()
        try? FileManager.default.removeItem(at: exportFolder)
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "forgetClips") {
            model.unlock.forget()
            ClipStore().deleteAll()
        }
        // Opens a given screen for CI screenshots: -show welcome, speak, playing, clip, new, teach, recordings, read, voices, settings, mac, update,
        // models, models-coming, models-away, models-alone, model, downloads, compare, compare-blind or compare-names.
        if let screen = UserDefaults.standard.string(forKey: "show") { show(screen) }
        #endif
        return true
    }

    #if DEBUG
    private func show(_ screen: String) {
        Task {
            try? await Task.sleep(for: .seconds(2))
            switch screen {
            case "clip":
                model.say("Good morning! This is Vocula. Try an effect, then share the clip.")
                await until { $0.finished && $0.playing == nil }
                if let clip = model.onStage { model.choose(.chipmunk, for: clip.id) }
                await until { $0.playing != nil }
                await until { $0.playing == nil }
            case "playing":
                model.say("Welcome aboard! The sky is clear, the coffee is hot, and your captain has promised not to sing. Sit back, look out of the window, and enjoy the quiet while it lasts.")
                await until { $0.sounding }
            case "teach", "read", "voices":
                // Silence stands in for the takes: a simulator has nobody to read the lines.
                model.tab = .teach
                let store = Standalone()
                if (try? store.voices().isEmpty) == true, let voice = try? store.createVoice(name: "My voice") {
                    for (line, seconds) in zip(Lines.all["en"]!, [3.4, 4.1]) {
                        let wav = wavData([Int16](repeating: 0, count: Int(24000 * seconds)), rate: 24000)
                        _ = try? store.addTake(voice: voice.id, wav: wav, transcript: line, language: "en")
                    }
                }
                await model.load()
                if screen == "read" { model.recorderFor = model.selection }
                if screen == "voices" { model.tab = .speak }
            case "recordings":
                model.rehearseRecordings()
            case "new":
                model.beginNewVoice()
            case "settings":
                model.showSettings()
            case "mac":
                model.showMac()
            case "models", "models-coming", "models-away", "model", "downloads":
                model.rehearseRecordings()
                model.rehearse(.usual(here: 2, coming: screen == "models-coming"))
                model.openModels(screen == "model" ? "voxcpm2" : nil)
                if screen == "downloads" { model.push(.downloads) }
                if screen == "models-away" { model.rehearseAway() }
            case "models-alone":
                model.openModels()
            case "compare", "compare-blind", "compare-names":
                model.rehearseComparison(screen)
            case "update":
                model.updates.rehearse(.app("0.2.1"))
            default:
                break
            }
            try? await Task.sleep(for: .seconds(1))  // Every opening animation is shorter.
            CADisplayLink(target: self, selector: #selector(drew)).add(to: .main, forMode: .common)
        }
    }

    private func until(_ done: (Turn) -> Bool) async {
        for _ in 0..<300 where !(model.onStage.map(done) ?? false) { try? await Task.sleep(for: .milliseconds(100)) }
    }

    private var frames = 0

    /// Once frames have kept coming, tells screenshots.sh that the screen is drawn.
    @objc private func drew(_ link: CADisplayLink) {
        frames += 1
        guard frames == 30 else { return }
        link.invalidate()
        try? Data().write(to: FileManager.default.temporaryDirectory.appending(path: "drawn"))
    }
    #endif
}
