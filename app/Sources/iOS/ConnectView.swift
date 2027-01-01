import SwiftUI

/// First run: how to pair, by scanning the Mac's code or pasting its link.
struct ConnectView: View {
    @Bindable var model: AppModel
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Clone your voice locally").font(Theme.serif(28)).padding(.top, 40)
            Text("Connect to your Mac").font(Theme.serif(20))
            Text("1. On the Mac, open Vocula and choose **iPhone access**.")
            Text("2. Turn it on.")
            Text("3. Scan the code with the \(UIDevice.current.model) Camera.")
            Spacer()
            Text("Or paste the pairing link").font(.caption).foregroundStyle(Theme.muted)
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
        }
        .padding(24)
        // On an iPad, keep the steps and the button together instead of at opposite edges.
        .frame(maxWidth: width == .regular ? 480 : nil, maxHeight: width == .regular ? 560 : nil)
    }
}
