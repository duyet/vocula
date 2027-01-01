import SwiftUI

/// First run: how to pair, by scanning the Mac's code or pasting its link.
struct ConnectView: View {
    @Bindable var model: AppModel

    var body: some View {
        // Scrolls, so nothing is cut off on a small screen or with the keyboard up.
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Clone your voice locally").font(Theme.serif(28)).padding(.top, 40)
                Text("Connect to your Mac").font(Theme.serif(20))
                Text("1. On the Mac, open Vocula and choose **iPhone access**.")
                Text("2. Turn it on.")
                Text("3. Scan the code with the \(UIDevice.current.model) Camera.")
                Text("Or paste the pairing link").font(.caption).foregroundStyle(Theme.muted).padding(.top, 24)
                TextField("vocula://pair?…", text: $model.link)
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if let error = model.error { Text(error).font(.caption).foregroundStyle(Theme.accent) }
                Button { model.offerPairing(model.link) } label: {
                    Text("Continue").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(model.link.isEmpty)
                Button { model.startDemo() } label: {
                    Text("Try without a Mac").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                Text("The demo speaks with the system voice and keeps everything on this device.")
                    .font(.caption).foregroundStyle(Theme.muted)
                Link("Privacy policy", destination: privacyPolicy).font(.caption)
            }
            .padding(24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

let privacyPolicy = URL(string: "https://github.com/duyet/vocula/blob/main/PRIVACY.md")!
