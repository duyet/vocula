import SwiftUI

/// What the voice's name opens: the voices, ways to add to them, and Settings as the last row.
/// On an iPad the voices are in the sidebar, so this is Settings alone.
struct MenuView: View {
    @Bindable var model: AppModel

    var body: some View {
        NavigationStack(path: $model.menuPath) {
            Group {
                if model.wide { SettingsPage(model: model) } else { voices }
            }
            .navigationDestination(for: MenuPage.self) { page in
                switch page {
                case .settings: SettingsPage(model: model)
                case .unlock: UnlockView(model: model).menuPage("Unlimited clips", model: model)
                case .advanced: AdvancedPage(model: model)
                case .mac: MacView(model: model)
                }
            }
        }
        .foregroundStyle(Theme.ink)
        .tint(Theme.accentText)
        .asks(model, inMenu: true)
        .presentationDetents(model.menuPath.isEmpty && !model.wide ? [.medium, .large] : [.large])
        .presentationDragIndicator(.visible)
    }

    private var voices: some View {
        List {
            VoiceRows(model: model)
            Section {
                if let voice = model.voice, !model.standalone {
                    plus("Add audio to \(voice.name)", run: model.addAudio)
                }
                plus("New voice", run: model.beginNewVoice)
                NavigationLink("Settings", value: MenuPage.settings)
            }
            .listRowBackground(Theme.surface)
        }
        .menuPage("Voices", model: model)
    }

    private func plus(_ title: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack {
                Text(title)
                Spacer()
                Image(systemName: "plus").foregroundStyle(Theme.muted)
            }
            .contentShape(Rectangle())
        }
        .foregroundStyle(Theme.ink)
    }
}

/// The voices, in the menu of an iPhone and the sidebar of an iPad.
struct VoiceRows: View {
    let model: AppModel
    private let device = UIDevice.current.model

    var body: some View {
        if model.standalone {
            Section {
                row(.builtIn, "On this \(device)", chosen: model.tab == .speak) {
                    model.creating = false
                    model.tab = .speak
                    model.showingMenu = false
                }
            }
            .listRowBackground(background)
        }
        if model.wide || !model.voices.isEmpty { list }
    }

    private var list: some View {
        Section {
            ForEach(model.voices) { voice in
                row(voice, detail(voice), chosen: !model.creating && voice.id == model.selection && (!model.standalone || model.tab == .teach)) {
                    model.open(voice)
                }
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) { model.deleting = voice.id }
                }
                .contextMenu {
                    Button("Delete voice…", systemImage: "trash", role: .destructive) { model.deleting = voice.id }
                }
            }
        } header: {
            if model.wide {
                HStack {
                    Text(model.standalone ? "Your recordings" : "Voices")
                    Spacer()
                    Button("New voice", systemImage: "plus", action: model.beginNewVoice)
                        .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
                }
            } else if model.standalone {
                Text("Your recordings")
            }
        }
        .listRowBackground(background)
    }

    private var background: Color? { model.wide ? nil : Theme.surface }

    private func detail(_ voice: Voice) -> String {
        if model.standalone { return "\(Int(voice.cleanSeconds)) s recorded" }
        return voice.ready ? voice.amount : "Needs a clean line"
    }

    private func row(_ voice: Voice, _ detail: String, chosen: Bool, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 12) {
                VoiceDot(palette: model.palette(of: voice))
                VStack(alignment: .leading, spacing: 1) {
                    Text(voice.name).lineLimit(1)
                    Text(detail).font(.footnote).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 0)
                if chosen { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Theme.accentText) }
            }
            .contentShape(Rectangle())
        }
        .foregroundStyle(Theme.ink)
        .accessibilityAddTraits(chosen ? .isSelected : [])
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
    let model: AppModel

    var body: some View {
        List {
            if model.unlock.limited || model.unlock.unlocked {
                Section {
                    NavigationLink(value: MenuPage.unlock) {
                        LabeledContent("Unlimited clips", value: model.unlock.unlocked ? "On" : "\(model.unlock.left) free left today")
                    }
                }
                .listRowBackground(Theme.surface)
            }
            Section {
                Button { model.openSettings() } label: {
                    LabeledContent("Microphone", value: microphone)
                }
                .foregroundStyle(Theme.ink)
                Link(destination: privacyPolicy) { Outside(title: "Privacy policy") }
            }
            .listRowBackground(Theme.surface)
            Section {
                NavigationLink("Advanced", value: MenuPage.advanced)
            }
            .listRowBackground(Theme.surface)
            VStack(spacing: 8) {
                ForkMark(size: 52).frame(width: 90, height: 72)
                Text("Vocula \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
                    .font(.footnote).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
        }
        .menuPage("Settings", model: model)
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
    private let device = UIDevice.current.model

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
    func menuPage(_ title: String, model: AppModel) -> some View {
        scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { model.showingMenu = false }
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
                Text((model.pairing.map { "This replaces \($0.host). " } ?? "")
                    + "What you type and record from now on is sent to this Mac, over an encrypted connection.")
            }
            .confirmationDialog(
                "Delete “\(model.doomed?.name ?? "")”?",
                isPresented: asking({ model.deleting != nil }, close: { model.deleting = nil }),
                titleVisibility: .visible, presenting: model.deleting
            ) { id in
                Button("Delete", role: .destructive) { Task { await model.deleteVoice(id) } }
            } message: { _ in
                Text(model.doomed?.belongings ?? "")
            }
    }
}
