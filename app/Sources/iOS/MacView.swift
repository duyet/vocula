import SwiftUI

/// Settings, Use with a Mac: what a Mac adds, and how to pair one, by scanning its code or pasting its link.
struct MacView: View {
    @Bindable var model: AppModel
    private let device = UIDevice.current.model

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
        .menuPage("Use with a Mac", model: model)
        .confirmationDialog("Stop using this Mac?", isPresented: $model.unpairing, titleVisibility: .visible) {
            Button("Unpair", role: .destructive) { model.unpair() }
        } message: {
            Text("Your voices stay on the Mac. This \(device) goes back to its built-in voice.")
        }
    }

    @ViewBuilder private var unpaired: some View {
        Section {
            fact("person.wave.2", "Speaks in your own voice, copied from your recordings")
            fact("checkmark.seal", "Checks each recording and uses the best ones")
            fact("text.quote", "Writes down what you say in more languages")
        } header: {
            Text("What a Mac adds")
        } footer: {
            Text("The model that copies a voice is too large for the \(device), so it runs on your Mac. You need an Apple silicon Mac with 16 GB of memory, awake and on the same network.")
        }
        Section("Pair") {
            step(1, "On the Mac, open Vocula and choose **iPhone access**.")
            step(2, "Turn it on.")
            step(3, "Scan the code with the \(device) Camera app.")
        }
        Section {
            Link("Get Vocula for the Mac", destination: URL(string: "https://github.com/duyet/vocula#readme")!)
        }
        Section {
            TextField("vocula://pair?…", text: $model.link)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Continue") { model.offerPairing(model.link) }.disabled(model.link.isEmpty)
        } header: {
            Text("Or paste the pairing link")
        } footer: {
            if let problem = model.linkProblem { Text(problem).foregroundStyle(Theme.record) }
        }
    }

    @ViewBuilder private func paired(_ mac: Pairing) -> some View {
        Section {
            LabeledContent("Mac", value: mac.host)
            LabeledContent(
                "Status",
                value: model.unpaired ? "No longer paired" : model.unreachable ? "Not reachable" : "Connected")
        } footer: {
            Text("The Mac keeps your voices and makes the speech.")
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
                    Text("Made on this \(device) before pairing. The Mac needs them to copy your voice.")
                }
            }
        }
        Section {
            Button("Unpair", role: .destructive) { model.unpairing = true }
        }
    }

    private func fact(_ symbol: String, _ text: String) -> some View {
        Label { Text(text) } icon: { Image(systemName: symbol).foregroundStyle(Theme.accentText) }
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        Label { Text(text) } icon: { Text("\(number)").fontWeight(.semibold).foregroundStyle(Theme.accentText) }
    }
}
