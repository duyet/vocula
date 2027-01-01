import SwiftUI

@main
struct TimbrePhoneApp: App {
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
}
