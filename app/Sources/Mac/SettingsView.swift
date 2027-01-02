import CoreImage.CIFilterBuiltins
import SwiftUI

/// Everything that is not needed every day.
struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Settings").font(.title2.weight(.semibold))
            VStack(spacing: 0) {
                row("waveform", .blue, "Voice model", modelDetail) {
                    Picker("Voice model", selection: Binding(
                        get: { model.selectedModel?.id ?? "" }, set: { id in Task { await model.choose(model: id) } })) {
                        ForEach(model.models) { item in
                            Text("\(item.label), \(String(format: "%.1f", item.downloadGb)) GB\(item.tested ? "" : ", untested")").tag(item.id)
                        }
                    }
                    .labelsHidden().fixedSize().disabled(model.voice == nil)
                }
                line
                row("iphone", .green, "iPhone access", model.sharing?.enabled == true ? "On for this network." : "Off. Nothing on your network can reach Vocula.") {
                    Toggle("iPhone access", isOn: Binding(
                        get: { model.sharing?.enabled ?? false },
                        set: { enabled in Task { await model.setPhoneAccess(enabled) } }))
                        .toggleStyle(.switch).labelsHidden().disabled(model.sharing == nil)
                }
                if let link = model.sharing?.link, let code = code(link) { pairing(code).transition(.opacity) }
                line
                row("mic.fill", .red, "Record from any app", "Hold the keys and read.") {
                    Text("⌃⌥R").font(.callout.monospaced().weight(.medium))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Theme.ink.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                        .accessibilityLabel("Control, Option and R")
                }
                line
                row("terminal.fill", .gray, "Use your voice in Claude Code", "Run this once in Terminal.") {
                    Button("Copy the command", systemImage: "doc.on.doc") { copy(Engine.mcpCommand) }.buttonStyle(Pill())
                        .help(Engine.mcpCommand)
                }
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
            .animation(Theme.move, value: model.sharing?.link)
            if let error = model.error { Text(error).foregroundStyle(Theme.record) }
            HStack {
                Text("Vocula \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
                    .foregroundStyle(Theme.muted)
                Link("Privacy policy", destination: privacyPolicy).foregroundStyle(Theme.accentText)
                Spacer()
                Button("Done") { model.showingSettings = false }
                    .buttonStyle(Pill(prominent: true)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
        .foregroundStyle(Theme.ink)
        .tint(Theme.accent)
        .background(Theme.background)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var modelDetail: String {
        guard let voice = model.voice else { return "Make a voice first. Each voice has its own." }
        if model.modelGone { return "The one chosen for \(voice.name) is not available any more." }
        return "Speaks for \(voice.name). The larger ones sound closer to you."
    }

    private var line: some View { Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 48) }

    private func row(
        _ symbol: String, _ color: Color, _ title: String, _ detail: String, @ViewBuilder control: () -> some View
    ) -> some View {
        HStack(spacing: 12) {
            Tile(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).fontWeight(.medium)
                Text(detail).font(.subheadline).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 8)
            control()
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
    }

    /// The code that pairs an iPhone.
    private func pairing(_ code: NSImage) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(nsImage: code)
                .resizable().interpolation(.none).frame(width: 128, height: 128)
                .padding(8)
                .background(.white, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.line))
                .accessibilityLabel("Pairing code")
            VStack(alignment: .leading, spacing: 8) {
                Text("Scan this with the iPhone's camera, on the same network.")
                Text("Anyone holding this code can use your voices, also with this window closed. Turning this off disconnects every iPhone.")
                    .font(.subheadline).foregroundStyle(Theme.muted)
                Button("Copy the link", systemImage: "link") { model.copyPairingLink() }.buttonStyle(Pill())
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.leading, 48).padding(.trailing, 12).padding(.bottom, 12)
    }

    private func code(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        guard let output = filter.outputImage, let image = CIContext().createCGImage(output, from: output.extent)
        else { return nil }
        return NSImage(cgImage: image, size: output.extent.size)
    }
}

/// A command to run in Terminal.
struct TerminalCommand: View {
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            Text(text).font(.callout.monospaced()).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Button("Copy", systemImage: "doc.on.doc") { copy(text) }
            .buttonStyle(Pill())
        }
        .padding(.leading, 13).padding([.vertical, .trailing], 7)
        .background(Theme.ink.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
    }
}

private func copy(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}
