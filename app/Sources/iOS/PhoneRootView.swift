import SwiftUI

struct PhoneRootView: View {
    @Bindable var model: AppModel
    @Environment(\.scenePhase) private var phase
    /// "iPhone" or "iPad", for sentences about the device in hand.
    private let device = UIDevice.current.model

    var body: some View {
        Group {
            if model.pairing == nil && !model.demo { ConnectView(model: model) } else { paired }
        }
        // A column on an iPad; no iPhone is this wide.
        .frame(maxWidth: 728)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Theme.ink)
        .tint(Theme.accent)
        .background(Theme.background.ignoresSafeArea())
        .onOpenURL { model.offerPairing($0.absoluteString) }
        .alert(
            "Connect to \(model.offer?.host ?? "this Mac")?",
            isPresented: Binding(get: { model.offer != nil }, set: { if !$0 { model.offer = nil } })
        ) {
            // Synchronous: the alert clears `offer` as soon as this returns.
            Button("Connect") { model.acceptPairing() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text((model.pairing.map { "This replaces \($0.host). " } ?? "")
                + "Your recordings and text will be sent to this Mac, over an encrypted connection.")
        }
    }

    private var paired: some View {
        VStack(spacing: 10) {
            header
            banners
            if let voice = model.voice {
                Picker("Screen", selection: $model.tab) {
                    ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 680)  // Not stretched across an iPad.
                .padding(.horizontal, 24)
                if model.tab == .teach {
                    TeachView(model: model, voice: voice)
                } else {
                    SpeakView(model: model, voice: voice)
                }
            } else if !model.unreachable && !model.unpaired {
                welcome
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .task { await model.load() }
        .onChange(of: phase) {
            if phase == .active && model.unreachable { Task { await model.load() } }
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

    private var header: some View {
        HStack {
            Menu {
                ForEach(model.voices) { voice in Button(voice.name) { model.selection = voice.id } }
                Divider()
                Button("New voice", systemImage: "plus") { model.beginNewVoice() }
                if let voice = model.voice {
                    Button("Delete \(voice.name)", systemImage: "trash", role: .destructive) { model.deleting = voice.id }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(model.voice?.name ?? "Vocula").font(Theme.serif(20))
                    Image(systemName: "chevron.down").font(.caption)
                }
            }
            Spacer()
            VoiceCount(count: model.voices.count)
            Menu {
                Link("Privacy policy", destination: privacyPolicy)
                if model.demo {
                    Button("Leave the demo") { model.unpair() }
                } else {
                    Button("Unpair from \(model.pairing?.host ?? "Mac")", role: .destructive) { model.unpair() }
                }
            } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44)
            }
            .accessibilityLabel("More")
        }
        .padding(.horizontal, 20)
    }

    @ViewBuilder private var banners: some View {
        if model.demo {
            Banner(
                text: "Demo: you hear the system voice, not yours. Your own voice needs the free Vocula Mac app.",
                action: "Connect a Mac", run: model.unpair)
        }
        if model.unpaired {
            Banner(text: "This \(device) is no longer paired.", action: "Pair again", run: model.unpair)
        } else if model.unreachable {
            Banner(
                text: "Can't reach your Mac. Keep it awake with Vocula running, on the same Wi-Fi, and allow Local Network.",
                action: "Try again", run: { Task { await model.load() } },
                second: ("Open Settings", model.openSettings))
        }
        if let error = model.error, !model.creating {
            Banner(text: error, action: "Try again", run: { Task { await model.load() } })
        }
        if model.micDenied {
            Banner(text: "Vocula cannot use the microphone.", action: "Open Settings", run: model.openSettings)
        }
        if !model.unsent.isEmpty && !model.sending {
            Banner(text: "Your last take was not sent.", action: "Send again", run: model.sendTake)
        }
    }

    private var welcome: some View {
        VStack(spacing: 14) {
            Spacer()
            Text("Clone your voice locally").font(Theme.serif(28)).multilineTextAlignment(.center)
            Text("Name it, then read a few lines aloud. Voices made on your Mac appear here too.")
                .foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            Button("New voice") { model.beginNewVoice() }.buttonStyle(.borderedProminent).controlSize(.large)
            Spacer()
        }
        .padding(.horizontal, 30)
    }
}
