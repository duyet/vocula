import CoreImage.CIFilterBuiltins
import SwiftUI

/// Everything that is not needed every day.
struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Settings").font(.title2.weight(.semibold))
            setting("Voice model") {
                Picker("Voice model", selection: Binding(get: { model.model }, set: { model.choose(model: $0) })) {
                    ForEach(model.models) { item in
                        Text("\(item.label), \(String(format: "%.1f", item.downloadGb)) GB\(item.tested ? "" : ", untested")").tag(item.id)
                    }
                }
                .labelsHidden()
            }
            phone
            setting("Record from any app") { Text("Hold Control, Option and R.").foregroundStyle(Theme.muted) }
            setting("Use your voice in Claude Code") { TerminalCommand(text: Engine.mcpCommand) }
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
        .padding(22)
        .frame(width: 500)
        .foregroundStyle(Theme.ink)
        .tint(Theme.accent)
        .background(Theme.background)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func setting(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).fontWeight(.medium)
            content()
        }
    }

    /// Turn iPhone access on or off, and show the code that pairs a phone.
    private var phone: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("iPhone access").fontWeight(.medium)
                    Text(model.sharing?.enabled == true
                        ? "Scan this with the iPhone's camera. Both must be on the same network."
                        : "Off. Nothing on your network can reach Vocula.")
                        .foregroundStyle(Theme.muted)
                }
                Spacer()
                Toggle("iPhone access", isOn: Binding(
                    get: { model.sharing?.enabled ?? false },
                    set: { enabled in Task { await model.setPhoneAccess(enabled) } }))
                    .toggleStyle(.switch).labelsHidden().disabled(model.sharing == nil)
            }
            if let link = model.sharing?.link, let code = code(link) {
                Image(nsImage: code)
                    .resizable().interpolation(.none).frame(width: 170, height: 170)
                    .padding(10)
                    .background(.white, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.line))
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Pairing code")
                Text("Anyone holding this code can use your voices, also with this window closed. Turning this off disconnects every iPhone.")
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Copy the link", systemImage: "doc.on.doc") { model.copyPairingLink() }.buttonStyle(Pill())
            }
        }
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
            Button("Copy", systemImage: "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
            .buttonStyle(Pill())
        }
        .padding(.leading, 13).padding([.vertical, .trailing], 7)
        .background(Theme.ink.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
    }
}
