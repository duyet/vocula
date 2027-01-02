import SwiftUI

struct RootView: View {
    @Bindable var model: AppModel

    var body: some View {
        Group {
            if let setup = model.setup {
                SetupView(model: model, setup: setup)
            } else {
                HStack(spacing: 0) {
                    sidebar.frame(width: 224).background(Theme.sidebar)
                    Rectangle().fill(Theme.line).frame(width: 1)
                    main.frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.background)
                }
            }
        }
        .foregroundStyle(Theme.ink)
        .tint(Theme.accent)
        .ignoresSafeArea()
        .task { await model.load() }
        .sheet(isPresented: $model.creating) { NewVoiceSheet(model: model) }
        .sheet(isPresented: $model.showingPhoneAccess) { PhoneAccessSheet(model: model) }
        .confirmationDialog(
            "Delete this voice and all its takes?",
            isPresented: Binding(get: { model.deleting != nil }, set: { if !$0 { model.deleting = nil } }),
            presenting: model.deleting
        ) { id in
            Button("Delete", role: .destructive) { Task { await model.deleteVoice(id) } }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Vocula").font(Theme.display(20)).padding(.horizontal, 10).padding(.bottom, 8)
            Button { model.beginNewVoice() } label: {
                Label("New voice", systemImage: "plus.circle.fill").foregroundStyle(Theme.accent)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(8).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Text("Voices").font(.caption).foregroundStyle(Theme.muted).padding(.horizontal, 10).padding(.top, 10)
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(model.voices) { voice in row(voice) }
                }
            }
            Button { Task { await model.showPhoneAccess() } } label: {
                Label("iPhone access", systemImage: "iphone")
                    .font(.callout).foregroundStyle(Theme.muted).padding(8).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { model.copySetup() } label: {
                Label("Copy Claude Code setup", systemImage: "terminal")
                    .font(.callout).foregroundStyle(Theme.muted).padding(8).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(Engine.mcpCommand)
        }
        .padding(10)
        .padding(.top, 34)  // Clear the window buttons.
    }

    private func row(_ voice: Voice) -> some View {
        Button { model.selection = voice.id } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(voice.name).lineLimit(1)
                Text(voice.ready ? "\(Int(voice.cleanSeconds)) s clean · ready" : "no clean take yet")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(model.selection == voice.id ? Theme.line : .clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { Button("Delete voice…", role: .destructive) { model.deleting = voice.id } }
    }

    private var main: some View {
        VStack(spacing: 0) {
            if let error = model.error, !model.creating {
                Banner(text: error, action: "Try again", run: { Task { await model.load() } })
            }
            if model.micDenied {
                Banner(text: "Vocula cannot use the microphone.", action: "Open System Settings", run: model.openSettings)
            }
            if !model.unsent.isEmpty && !model.sending {
                Banner(text: "Your last take was not saved.", action: "Try again", run: model.sendTake)
            }
            if let voice = model.voice {
                tabs.frame(maxWidth: .infinity)
                    .overlay(alignment: .trailing) { VoiceCount(count: model.voices.count).padding(.trailing, 20) }
                    .padding(.top, 14)
                if model.tab == .teach {
                    TeachView(model: model, voice: voice)
                } else {
                    SpeakView(model: model, voice: voice)
                }
            } else {
                welcome
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var tabs: some View {
        HStack(spacing: 2) {
            ForEach(Tab.allCases, id: \.self) { tab in
                Button { model.tab = tab } label: {
                    Text(tab.rawValue).padding(.horizontal, 20).padding(.vertical, 5)
                        .background(model.tab == tab ? Theme.surface : .clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Theme.bubble, in: Capsule())
        .animation(.snappy(duration: 0.2), value: model.tab)
    }

    private var welcome: some View {
        VStack(spacing: 14) {
            Spacer()
            Text("Clone your voice locally").font(Theme.display(32))
            Text("Name it, then read a few lines aloud. One clean line is enough to try it.")
                .foregroundStyle(Theme.muted)
            Button("New voice") { model.beginNewVoice() }.buttonStyle(.borderedProminent).controlSize(.large)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}
