import SwiftUI

struct PhoneRootView: View {
    @Bindable var model: AppModel
    @Environment(\.scenePhase) private var phase
    /// "iPhone" or "iPad", for sentences about the device in hand.
    private let device = UIDevice.current.model

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            if model.welcomed { screens } else { WelcomeView(model: model) }
        }
        .foregroundStyle(Theme.ink)
        .tint(Theme.accent)
        .task { await model.load() }
        .onChange(of: phase) {
            if phase == .active && model.unreachable { Task { await model.load() } }
        }
        .onOpenURL { model.open($0.absoluteString) }
        .confirmsPairing(model, inSettings: false)
        .sheet(isPresented: $model.showingSettings, onDismiss: { model.settingsPath = [] }) {
            SettingsView(model: model)
        }
        .sheet(isPresented: $model.creating) { NewVoiceSheet(model: model) }
        .confirmationDialog(
            "Delete this voice and all its takes?",
            isPresented: Binding(get: { model.deleting != nil }, set: { if !$0 { model.deleting = nil } }),
            titleVisibility: .visible, presenting: model.deleting
        ) { id in
            Button("Delete", role: .destructive) { Task { await model.deleteVoice(id) } }
        }
    }

    private var screens: some View {
        TabView(selection: $model.tab) {
            screen(.speak).tabItem { Label("Speak", systemImage: "waveform") }.tag(Tab.speak)
            screen(.teach).tabItem { Label("Teach", systemImage: "mic") }.tag(Tab.teach)
        }
    }

    private func screen(_ tab: Tab) -> some View {
        NavigationStack {
            VStack(spacing: 0) {
                banners
                content(tab)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Theme.background.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { title(tab) }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { model.showingSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
            }
        }
    }

    @ViewBuilder private func content(_ tab: Tab) -> some View {
        if tab == .speak, let speaker = model.speaker {
            SpeakView(model: model, voice: speaker)
        } else if tab == .teach, let voice = model.voice {
            TeachView(model: model, voice: voice)
        } else if !model.unreachable && !model.unpaired {
            noVoice
        }
    }

    @ViewBuilder private func title(_ tab: Tab) -> some View {
        if model.voices.isEmpty || tab == .speak && model.standalone {
            Text("Vocula").font(Theme.serif(20))
        } else {
            Menu {
                ForEach(model.voices) { voice in Button(voice.name) { model.selection = voice.id } }
                Divider()
                Button("New voice", systemImage: "plus") { model.beginNewVoice() }
                if let voice = model.voice {
                    Button("Delete \(voice.name)", systemImage: "trash", role: .destructive) { model.deleting = voice.id }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(model.voice?.name ?? "Vocula").font(Theme.serif(20)).lineLimit(1)
                    Image(systemName: "chevron.down").font(.caption)
                }
                .foregroundStyle(Theme.ink)
            }
        }
    }

    @ViewBuilder private var banners: some View {
        if model.unpaired {
            Banner(
                text: "Your Mac no longer accepts this \(device).", action: "Pair again", run: model.showMac,
                second: ("Use without a Mac", model.unpair))
        } else if model.unreachable {
            Banner(
                text: "Can't reach your Mac. Keep it awake with Vocula running, on the same Wi-Fi, and allow Local Network.",
                action: "Try again", run: { Task { await model.load() } },
                second: ("Open Settings", model.openSettings))
        } else if model.offersMove {
            Banner(
                text: "\(model.recordingsHere) on this \(device) can move to your Mac, to copy your voice from.",
                action: model.movingTakes ? "Moving…" : "Move",
                run: { Task { await model.moveTakes() } },
                second: ("Not now", { model.offersMove = false }))
        }
        if let error = model.error, !model.creating {
            Banner(text: error, action: "Try again", run: { Task { await model.load() } })
        }
        if model.micDenied {
            Banner(text: "Vocula cannot use the microphone.", action: "Open Settings", run: model.openSettings)
        }
        if !model.unsent.isEmpty && !model.sending {
            Banner(
                text: model.standalone ? "Your last take was not saved." : "Your last take was not sent.",
                action: model.standalone ? "Save again" : "Send again", run: model.sendTake)
        }
    }

    private var noVoice: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: "mic").font(.largeTitle).foregroundStyle(Theme.accent)
                Text("Record your voice").font(Theme.serif(28)).multilineTextAlignment(.center)
                Text(model.standalone
                    ? "Read a few short lines. They stay on this \(device). Speaking in your own voice needs a Mac, which is optional."
                    : "Name it, then read a few lines aloud. Voices made on your Mac appear here too.")
                    .foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                Button { model.beginNewVoice() } label: {
                    Text(model.standalone ? "Record lines" : "New voice").foregroundStyle(.white)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                if model.standalone {
                    Button("About your own voice") { model.showMac() }.linkStyle().font(.callout)
                }
            }
            .frame(maxWidth: 420)
            .padding(.horizontal, 30)
            .padding(.top, 72)
            .frame(maxWidth: .infinity)
        }
    }
}
