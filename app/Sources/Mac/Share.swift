import SwiftUI
import UniformTypeIdentifiers

struct ShareButton: View {
    let model: AppModel
    let turn: Turn

    var body: some View {
        Menu { ShareActions(model: model, turn: turn) } label: {
            Label("Export", systemImage: "square.and.arrow.up")
        }
        .menuStyle(.button)
        .buttonStyle(Pill())
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

struct ShareActions: View {
    let model: AppModel
    let turn: Turn

    var body: some View {
        Button("Save as M4A, smaller…") { save(.m4a) }
        Button("Save as WAV, full quality…") { save(.wav) }
        Divider()
        if let file = turn.file {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            Button("Copy file path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(file.path, forType: .string)
            }
        }
    }

    private func save(_ format: AudioFormat) {
        Task {
            guard let clip = await model.render(turn.id, as: format) else { return }
            defer { try? FileManager.default.removeItem(at: clip) }
            let panel = NSSavePanel()
            panel.nameFieldStringValue = clip.lastPathComponent
            panel.allowedContentTypes = [format == .m4a ? .mpeg4Audio : .wav]
            panel.message = "Tell people it was made, not recorded."
            guard panel.runModal() == .OK, let place = panel.url else { return }
            do {
                // Not by moving the clip: the sandbox allows writing to this one place only.
                try Data(contentsOf: clip).write(to: place)
            } catch {
                model.error = error.localizedDescription
            }
        }
    }
}
