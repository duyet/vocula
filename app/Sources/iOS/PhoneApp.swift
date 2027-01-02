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
        // Opens a given screen for CI screenshots: -show welcome, speak, clip, record, teach, settings or mac.
        if let screen = UserDefaults.standard.string(forKey: "show") { show(screen) }
        #endif
        return true
    }

    #if DEBUG
    private func show(_ screen: String) {
        if screen == "welcome" { return }
        model.welcomed = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            switch screen {
            case "clip":
                model.say("Good morning! This is Vocula. Try an effect, then export the clip.")
            case "record":
                model.tab = .teach
            case "teach":
                // Silence stands in for the takes: a simulator has nobody to read the lines.
                model.tab = .teach
                let store = Standalone()
                guard let voice = try? store.createVoice(name: "My voice") else { return }
                for (line, seconds) in zip(Lines.all["en"]!, [3.4, 4.1]) {
                    let wav = wavData([Int16](repeating: 0, count: Int(24000 * seconds)), rate: 24000)
                    _ = try? store.addTake(voice: voice.id, wav: wav, transcript: line, language: "en")
                }
                model.unpair()  // Reads the recordings again.
            case "settings":
                model.showingSettings = true
            case "mac":
                model.showMac()
            default:
                break
            }
        }
    }
    #endif
}
