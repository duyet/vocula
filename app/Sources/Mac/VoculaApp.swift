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
            case "compare", "compare-making", "compare-blind", "compare-names", "compare-few":
                rehearseComparison(screen)
            case "update": updates.rehearse(.app("0.2.1"))
            case "update-model": updates.rehearse(.model(NewModel(id: "voxcpm2", name: "VoxCPM2", language: "vi")))
            case "models", "models-first", "models-states", "model", "model-unmeasured", "cleanup":
                rehearseRecordings()
                rehearse(screen == "models-states" ? .everyState : .usual(here: screen == "models-first" ? 0 : 2))
                openModels(screen == "model" ? "voxcpm2" : screen == "model-unmeasured" ? "chatterbox" : nil)
                if screen == "cleanup" { beginCleanUp() }
            case "options":
                text = "Most backups fail on the day you need them. Here is a small habit that fixes it."
                style = "Calm"
            case "playing":
                await rehearse("Most backups fail on the day you need them. Here is a small habit that fixes it. Once a month, pick one file and restore it somewhere new, and then open it to see that it is whole.")
            case "voice":
                // One's own voice: a ready sentence is made, so the next tap plays it again.
                tab = .speak
                await rehearse(suggestions[0])
            case "clip":
                await rehearse("The first clip, which is still here.")
                await rehearse("Good morning! This is Vocula.")
            default: break
            }
        }
    }
}
#endif
