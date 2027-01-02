import AVFoundation
import SwiftUI

/// Settings, Advanced, Use a Mac: what a Mac adds, and how to pair one, by scanning its code or pasting its link.
struct MacView: View {
    @Bindable var model: AppModel
    @State private var camera = AVCaptureDevice.authorizationStatus(for: .video)

    var body: some View {
        List {
            Group {
                if let mac = model.pairing {
                    paired(mac)
                } else {
                    unpaired
                }
            }
            .listRowBackground(Theme.surface)
        }
        .menuPage("Use a Mac", model: model)
        .confirmationDialog("Stop using this Mac?", isPresented: $model.unpairing, titleVisibility: .visible) {
            Button("Unpair", role: .destructive) { model.unpair() }
        } message: {
            Text("Your voices stay on the Mac. This \(device) goes back to its built-in voice."
                + (model.losesClips(to: nil) ? " The clips the Mac made are deleted from it." : ""))
        }
    }

    // MARK: No Mac yet

    @ViewBuilder private var unpaired: some View {
        Section {
            scan
            Button {
                model.offerPairing(UIPasteboard.general.string ?? "")
            } label: {
                Label("Paste the link", systemImage: "doc.on.doc").frame(maxWidth: .infinity)
            }
            .buttonStyle(Pill())
            .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
        } header: {
            Text("On the Mac, open Vocula, then **Settings**, and turn on **iPhone access**. Then scan the code it shows.")
                .font(.callout).foregroundStyle(Theme.ink).textCase(nil).padding(.bottom, 8)
        } footer: {
            if let problem = model.linkProblem { Text(problem).foregroundStyle(Theme.record) }
        }
        .listRowSeparator(.hidden)
        Section {
            fact("person.wave.2", "Speaks in your own voice, copied from your recordings")
            fact("checkmark.seal", "Checks each recording and uses the best ones")
            fact("text.quote", "Writes down what you say in more languages")
        } header: {
            Text("What a Mac adds")
        } footer: {
            Text("The model that copies a voice is too large for the \(device), so it runs on your Mac. You need an Apple silicon Mac with 16 GB of memory, awake and on the same network.")
        }
        Section {
            Link(destination: URL(string: "https://github.com/duyet/vocula#readme")!) {
                Outside(title: "Get Vocula for the Mac")
            }
        }
    }

    private var scan: some View {
        ZStack {
            Color(white: 0.11)
            if !CodeScanner.hasCamera || camera == .denied || camera == .restricted {
                VStack(spacing: 4) {
                    Image(systemName: "qrcode.viewfinder").font(.largeTitle)
                    Text("Scan the code with the Camera app").multilineTextAlignment(.center)
                    if camera == .denied { Button("Open Settings", action: model.openSettings).buttonStyle(Pill(wide: false)) }
                }
                .padding(20)
            } else if camera == .authorized {
                CodeScanner(found: model.offerPairing)
                RoundedRectangle(cornerRadius: 18).stroke(.white, lineWidth: 2).frame(width: 150, height: 150)
            } else {
                Button("Scan the code", systemImage: "qrcode.viewfinder") {
                    Task {
                        _ = await AVCaptureDevice.requestAccess(for: .video)
                        camera = AVCaptureDevice.authorizationStatus(for: .video)
                    }
                }
                .buttonStyle(Pill(prominent: true))
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity).frame(height: 230)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 12, trailing: 0))
    }

    // MARK: Paired

    @ViewBuilder private func paired(_ mac: Pairing) -> some View {
        Section {
            Toggle(isOn: Binding(get: { model.usesMac }, set: model.setUsesMac)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Use \(mac.host)")
                    Text(status).font(.footnote).foregroundStyle(Theme.muted)
                }
            }
            .tint(Theme.accent)
        } footer: {
            Text(model.standalone
                ? "This \(device) works on its own. It uses the Mac again when the Mac can be reached and this is on."
                : "Speech is made on the Mac. Text and recordings go to it over an encrypted connection.")
        }
        if model.takesHere > 0 {
            Section {
                Button(model.movingTakes ? "Moving…" : "Move \(model.recordingsHere) to the Mac") {
                    Task { await model.moveTakes() }
                }
                .disabled(model.movingTakes || model.unreachable || model.unpaired)
            } footer: {
                // The screen with the banners is behind this one.
                if let error = model.error {
                    Text(error).foregroundStyle(Theme.record)
                } else {
                    Text("Made on this \(device) without the Mac, which needs them to copy your voice.")
                }
            }
        }
        Section {
            Button("Unpair", role: .destructive) { model.unpairing = true }
        }
    }

    private var status: String {
        if model.loading { return "Connecting…" }
        if !model.usesMac { return "Off" }
        if model.unpaired { return "No longer paired" }
        return model.away || model.unreachable ? "Away" : "Connected"
    }

    private func fact(_ symbol: String, _ text: String) -> some View {
        Label { Text(text) } icon: { Image(systemName: symbol).foregroundStyle(Theme.accentText) }
    }
}
