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
        #if DEBUG
        // Opens a given screen for CI screenshots: -show speak, playing, clip, new, teach, read, menu, settings or mac.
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
            case "playing":
                model.say("Each word lights up as it is said, and the voice above moves along with it. This goes on for a while, so that there is time to take a picture before the last word has been heard.")
                await until { $0.sounding }
                try? await Task.sleep(for: .seconds(2))  // Some way into the words.
            case "teach", "read", "menu":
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
                if screen == "menu" {
                    model.tab = .speak
                    model.showingMenu = true
                }
            case "new":
                model.beginNewVoice()
            case "settings":
                model.showSettings()
            case "mac":
                model.showMac()
            default:
                break
            }
            CADisplayLink(target: self, selector: #selector(drew)).add(to: .main, forMode: .common)
        }
    }

    private func until(_ done: (Turn) -> Bool) async {
        for _ in 0..<300 where !(model.onStage.map(done) ?? false) { try? await Task.sleep(for: .milliseconds(100)) }
    }

    private var frames = 0

    /// After two seconds of frames, past every opening animation, tells screenshots.sh that the screen is drawn.
    @objc private func drew(_ link: CADisplayLink) {
        frames += 1
        guard frames == 120 else { return }
        link.invalidate()
        try? Data().write(to: FileManager.default.temporaryDirectory.appending(path: "drawn"))
    }
    #endif
}
