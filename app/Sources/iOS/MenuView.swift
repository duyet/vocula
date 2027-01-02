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
            if let voice = model.voice, !model.standalone {
                Section {
                    Button("Add audio to \(voice.name)", systemImage: "mic") {
                        model.tab = .teach
                        model.showingMenu = false
                    }
                }
                .listRowBackground(Theme.surface)
            }
            Section {
                NavigationLink(value: MenuPage.settings) { Label("Settings", systemImage: "gearshape") }
            }
            .listRowBackground(Theme.surface)
        }
        .menuPage("Voices", model: model)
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
                    model.tab = .speak
                    model.showingMenu = false
                }
            }
            .listRowBackground(background)
        }
        Section {
            ForEach(model.voices) { voice in
                row(voice, detail(voice), chosen: voice.id == model.selection && (!model.standalone || model.tab == .teach)) {
                    model.open(voice)
                }
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) { model.deleting = voice.id }
                }
                .contextMenu {
                    Button("Delete voice…", systemImage: "trash", role: .destructive) { model.deleting = voice.id }
                }
            }
            Button(model.standalone ? "Record a voice" : "New voice", systemImage: "plus") { model.beginNewVoice() }
                .foregroundStyle(Theme.accentText)
        } header: {
            if model.standalone { Text("Your recordings") } else if model.wide { Text("Voices") }
        } footer: {
            if model.standalone { Text("Speaking in your own voice needs a Mac, which is optional.") }
        }
        .listRowBackground(background)
    }

    private var background: Color? { model.wide ? nil : Theme.surface }

    private func detail(_ voice: Voice) -> String {
        let seconds = "\(Int(voice.cleanSeconds)) s"
        if model.standalone { return "\(seconds) recorded" }
        if !voice.ready { return "Needs a clean line" }
        return seconds + (voice.cleanSeconds >= voice.bestSeconds ?? 12 ? ", best"
            : voice.cleanSeconds >= voice.minSeconds ?? 5 ? ", good" : "")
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

private struct SettingsPage: View {
    let model: AppModel

    var body: some View {
        List {
            Section {
                Button { model.openSettings() } label: {
                    LabeledContent("Microphone", value: microphone)
                }
                .foregroundStyle(Theme.ink)
                Link("Privacy policy", destination: privacyPolicy)
            }
            .listRowBackground(Theme.surface)
            Section {
                NavigationLink(value: MenuPage.mac) {
                    LabeledContent("Use with a Mac", value: model.standalone ? "Off" : "Paired")
                }
            } header: {
                Text("Advanced")
            } footer: {
                Text("Optional. A Mac adds speech in your own voice.")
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
            .sheet(isPresented: asking({ model.creating }, close: { model.creating = false })) {
                NewVoiceSheet(model: model)
            }
            .confirmationDialog(
                "Delete this voice and all its recordings?",
                isPresented: asking({ model.deleting != nil }, close: { model.deleting = nil }),
                titleVisibility: .visible, presenting: model.deleting
            ) { id in
                Button("Delete", role: .destructive) { Task { await model.deleteVoice(id) } }
            }
    }
}
