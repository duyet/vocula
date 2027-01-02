import SwiftUI

/// Settings, and the pages behind it.
struct MenuView: View {
    @Bindable var model: AppModel

    var body: some View {
        NavigationStack(path: $model.menuPath) {
            SettingsPage(model: model)
                .navigationDestination(for: MenuPage.self) { page in
                    switch page {
                    case .unlock: UnlockView(model: model).menuPage("Unlimited clips", model: model)
                    case .advanced: AdvancedPage(model: model)
                    case .mac: MacView(model: model)
                    case .models(let page): ModelsScreen(model: model, page: page, inMenu: true)
                    }
                }
        }
        .foregroundStyle(Theme.ink)
        .tint(Theme.accentText)
        .asks(model, inMenu: true)
        .presentationDragIndicator(.visible)
    }
}

/// A row that leaves the app.
struct Outside: View {
    let title: String

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Image(systemName: "arrow.up.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
        }
        .foregroundStyle(Theme.ink)
        .contentShape(Rectangle())
    }
}

private struct SettingsPage: View {
    @Bindable var model: AppModel

    var body: some View {
        List {
            if model.unlock.limited || model.unlock.unlocked {
                Section {
                    NavigationLink(value: MenuPage.unlock) {
                        row("Unlimited clips", "infinity", .orange, model.unlock.unlocked ? "On" : "\(model.unlock.left) of \(FreeClips.daily) left today")
                    }
                }
                .listRowBackground(Theme.surface)
            }
            if !model.wide {  // An iPad has them beside its voices.
                Section {
                    NavigationLink(value: MenuPage.models(.list)) {
                        row("Voice models", "cube.fill", .teal, model.standalone ? "" : model.selectedModel?.label ?? "")
                    }
                }
                .listRowBackground(Theme.surface)
            }
            Section {
                Picker(selection: $model.shareFormat) {
                    Text("M4A, smaller").tag(AudioFormat.m4a)
                    Text("WAV, full quality").tag(AudioFormat.wav)
                } label: {
                    HStack(spacing: 12) { Tile(symbol: "square.and.arrow.up", color: .blue); Text("Share as") }
                }
            } footer: {
                Text("When you share a clip, tell people it was made, not recorded.")
            }
            .listRowBackground(Theme.surface)
            Section {
                Button { model.openSettings() } label: { row("Microphone", "mic.fill", .red, microphone) }
                    .foregroundStyle(Theme.ink)
                Link(destination: privacyPolicy) {
                    HStack(spacing: 12) { Tile(symbol: "hand.raised.fill", color: .indigo); Outside(title: "Privacy policy") }
                }
            }
            .listRowBackground(Theme.surface)
            Section {
                NavigationLink(value: MenuPage.advanced) { row("Advanced", "gearshape.2.fill", .gray) }
            }
            .listRowBackground(Theme.surface)
            VStack(spacing: 8) {
                ForkMark(size: 44).frame(width: 90, height: 60)
                Text("Vocula \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
                    .font(.footnote).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
        }
        .listSectionSpacing(.compact)
        .menuPage("Settings", model: model)
    }

    private func row(_ title: String, _ symbol: String, _ color: Color, _ value: String = "") -> some View {
        HStack(spacing: 12) {
            Tile(symbol: symbol, color: color)
            if value.isEmpty { Text(title) } else { LabeledContent(title, value: value) }
        }
    }

    private var microphone: String {
        switch Recorder.permission {
        case .authorized: "Allowed"
        case .notDetermined: "Not asked yet"
        default: "Off"
        }
    }
}

private struct AdvancedPage: View {
    let model: AppModel

    var body: some View {
        List {
            Section {
                LabeledContent("Speech is made", value: model.standalone ? "On this \(device)" : "On your Mac")
                NavigationLink(value: MenuPage.mac) {
                    LabeledContent("Use a Mac", value: model.pairing == nil || !model.usesMac ? "Off" : model.away ? "Away" : "On")
                }
            }
            .listRowBackground(Theme.surface)
        }
        .menuPage("Advanced", model: model)
    }
}

extension View {
    func menuPage(_ title: String, model: AppModel, done: Bool = true) -> some View {
        scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if done {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { model.showingMenu = false }
                    }
                }
            }
    }

    /// The questions that can come up anywhere. A screen under a sheet cannot show one, so the menu
    /// has its own, and only the one in front asks.
    func asks(_ model: AppModel, inMenu: Bool) -> some View {
        modifier(Questions(model: model, inMenu: inMenu))
    }
}

private struct Questions: ViewModifier {
    let model: AppModel
    let inMenu: Bool

    private func asking(_ open: @escaping () -> Bool, close: @escaping () -> Void) -> Binding<Bool> {
        Binding(get: { open() && model.showingMenu == inMenu }, set: { if !$0 { close() } })
    }

    func body(content: Content) -> some View {
        content
            .alert(
                "Connect to \(model.offer?.host ?? "this Mac")?",
                isPresented: asking({ model.offer != nil }, close: { model.offer = nil })
            ) {
                // Synchronous: the alert clears `offer` as soon as this returns.
                Button("Connect") { model.acceptPairing() }
                Button("Cancel", role: .cancel) {}
            } message: {
                // Asked before the Mac in a link is trusted.
                Text((model.pairing.map { $0.cert == model.offer?.cert ? "" : "This replaces \($0.host). " } ?? "")
                    + (model.losesClips(to: model.offer) ? "The clips it made are deleted from this \(device). " : "")
                    + "What you type and record from now on is sent to this Mac, over an encrypted connection.")
            }
            .confirmationDialog(
                "Delete “\(model.doomed?.name ?? "")”?",
                isPresented: asking({ model.deleting != nil }, close: { model.deleting = nil }),
                titleVisibility: .visible, presenting: model.deleting
            ) { id in
                Button("Delete", role: .destructive) { Task { await model.deleteVoice(id) } }
            } message: { _ in
                Text(model.belongings)
            }
    }
}
