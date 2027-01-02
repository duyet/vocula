import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Global press-and-hold ⌃⌥R. Carbon hot keys need no Accessibility permission.
final class HotKey {
    private let onPress: () -> Void
    private let onRelease: () -> Void
    private var hotKey: EventHotKeyRef?

    init(onPress: @escaping () -> Void, onRelease: @escaping () -> Void) {
        self.onPress = onPress
        self.onRelease = onRelease
        var events = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return noErr }
            let hotKey = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
            if GetEventKind(event) == UInt32(kEventHotKeyPressed) { hotKey.onPress() } else { hotKey.onRelease() }
            return noErr
        }, events.count, &events, Unmanaged.passUnretained(self).toOpaque(), nil)
        RegisterEventHotKey(
            UInt32(kVK_ANSI_R), UInt32(controlKey | optionKey),
            EventHotKeyID(signature: OSType(0x564F_434C), id: 1), GetApplicationEventTarget(), 0, &hotKey)
    }
}

/// The line and input level, floating above other apps while the hot key is held.
@MainActor
final class RecordPanel {
    private var panel: NSPanel?

    func show(_ model: AppModel) {
        guard panel == nil else { return }
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 210),
            styleMask: [.titled, .nonactivatingPanel, .hudWindow], backing: .buffered, defer: false)
        panel.title = "Vocula is listening"
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false  // The point is to show while another app is in front.
        panel.contentView = NSHostingView(rootView: PanelView(model: model))
        panel.center()
        panel.orderFrontRegardless()
        self.panel = panel
    }

    func hide() {
        panel?.close()
        panel = nil
    }
}

private struct PanelView: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 14) {
            if model.line.isEmpty {
                Text(model.heard.isEmpty ? "Say anything" : model.heard)
                    .font(Theme.display(18))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .truncationMode(.head)  // The newest words matter.
            } else {
                PracticeLine(model: model, size: 18)
            }
            LiveWave(model: model)
        }
        .padding(20)
        .frame(width: 460, height: 210)
        .foregroundStyle(Theme.ink)
    }
}
