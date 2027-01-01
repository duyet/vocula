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
        Demo.clear()  // A demo ends when the app does.
        #if DEBUG
        // Opens a given screen for CI screenshots: -demo, -speak.
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-demo") else { return true }
        model.startDemo()
        if arguments.contains("-speak") {
            Task {
                try? await Task.sleep(for: .seconds(2))
                model.tab = .speak
                model.text = "Good morning! This is the Vocula demo. Try an effect, then export the clip."
                model.send()
            }
        }
        #endif
        return true
    }
}
