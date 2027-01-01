import SwiftUI

@main
struct VoculaApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate

    var body: some Scene {
        Window("Vocula", id: "main") {
            RootView(model: delegate.model)
                .frame(minWidth: 760, minHeight: 560)
        }
        .windowResizability(.contentMinSize)
        .windowStyle(.hiddenTitleBar)
    }
}

@MainActor
final class Delegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private let panel = RecordPanel()
    private var hotKey: HotKey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        hotKey = HotKey(
            onPress: { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.model.tab = .teach  // Where a free take is checked before saving.
                    self.model.startRecording()
                    if self.model.recording { self.panel.show(self.model) }
                }
            },
            onRelease: { [weak self] in
                MainActor.assumeIsolated {
                    self?.model.stopRecording()
                    self?.panel.hide()
                    if self?.model.lines.isEmpty == true { NSApp.activate(ignoringOtherApps: true) }
                }
            })
    }

    // Stay alive with the window closed so the hot key keeps working.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
