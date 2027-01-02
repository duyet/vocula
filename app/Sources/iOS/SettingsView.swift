import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        NavigationStack(path: $model.settingsPath) {
            List {
                Section {
                    NavigationLink(value: SettingsPage.mac) {
                        LabeledContent {
                            Text(model.standalone ? "Off" : "Paired")
                        } label: {
                            Label("Use with a Mac", systemImage: "laptopcomputer")
                        }
                    }
                } footer: {
                    Text("Optional. A Mac adds speech in your own voice.")
                }
                .listRowBackground(Theme.surface)
                Section("About") {
                    Link("Privacy policy", destination: privacyPolicy)
                    LabeledContent(
                        "Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                }
                .listRowBackground(Theme.surface)
            }
            .settingsPage("Settings", model: model)
            .navigationDestination(for: SettingsPage.self) { _ in MacView(model: model) }
        }
        .tint(Theme.accent)
        .confirmsPairing(model, inSettings: true)
    }
}

extension View {
    func settingsPage(_ title: String, model: AppModel) -> some View {
        scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { model.showingSettings = false }
                }
            }
    }

    /// Asks before the Mac in a link is trusted. A screen under a sheet cannot show an alert, so
    /// Settings has its own, and only the one in front asks.
    func confirmsPairing(_ model: AppModel, inSettings: Bool) -> some View {
        alert(
            "Connect to \(model.offer?.host ?? "this Mac")?",
            isPresented: Binding(
                get: { model.offer != nil && model.showingSettings == inSettings },
                set: { if !$0 { model.offer = nil } })
        ) {
            // Synchronous: the alert clears `offer` as soon as this returns.
            Button("Connect") { model.acceptPairing() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text((model.pairing.map { "This replaces \($0.host). " } ?? "")
                + "What you type and record from now on is sent to this Mac, over an encrypted connection.")
        }
    }
}
