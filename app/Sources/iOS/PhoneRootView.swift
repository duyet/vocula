import SwiftUI

struct PhoneRootView: View {
    @Bindable var model: AppModel
    @Environment(\.scenePhase) private var phase
    @Environment(\.horizontalSizeClass) private var width
    /// "iPhone" or "iPad", for sentences about the device in hand.
    private let device = UIDevice.current.model

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            if !model.welcomed {
                WelcomeView(model: model).transition(.opacity.combined(with: .scale(scale: 1.06)))
            } else if width == .regular {
                sideBySide.transition(.opacity)
            } else {
                stacked.transition(.opacity)
            }
        }
        .animation(Theme.move, value: model.welcomed)
        .foregroundStyle(Theme.ink)
        .tint(Theme.accentText)
        .task { await model.load() }
        .onChange(of: width, initial: true) { model.wide = width == .regular }
        .onChange(of: phase) {
            if phase == .active && model.unreachable { Task { await model.load() } }
        }
        .onOpenURL { model.open($0.absoluteString) }
        .asks(model, inMenu: false)
        .sheet(isPresented: $model.showingMenu, onDismiss: { model.menuPath = [] }) { MenuView(model: model) }
    }

    /// An iPhone: speaking is the screen, and recording is a page on top of it.
    private var stacked: some View {
        NavigationStack {
            page { SpeakScreen(model: model) }
                .toolbar { ToolbarItem(placement: .principal) { voiceName } }
                .navigationDestination(isPresented: recording) { recordPage }
        }
    }

    private var recording: Binding<Bool> {
        Binding(get: { model.tab == .teach && model.voice != nil }, set: { if !$0 { model.tab = .speak } })
    }

    /// An iPad: everything in the sidebar, as in the window on a Mac.
    private var sideBySide: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            List {
                Section {
                    place("Speak", "text.bubble", .speak)
                    if model.voice != nil { place(model.standalone ? "Recordings" : "Add audio", "mic", .teach) }
                }
                VoiceRows(model: model)
                Section {
                    Button("Settings", systemImage: "gearshape") { model.showSettings() }.foregroundStyle(Theme.ink)
                }
            }
            .listStyle(.sidebar)
            .navigationTitle("Vocula")
            .toolbar(removing: .sidebarToggle)
            .navigationSplitViewColumnWidth(280)
        } detail: {
            NavigationStack {
                if model.tab == .teach, model.voice != nil {
                    recordPage
                } else {
                    page { SpeakScreen(model: model) }.navigationTitle(model.speaker?.name ?? "Vocula")
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
    }

    private func place(_ title: String, _ symbol: String, _ tab: Tab) -> some View {
        Button(title, systemImage: symbol) { model.tab = tab }
            .foregroundStyle(Theme.ink)
            .fontWeight(model.tab == tab ? .semibold : .regular)
            .accessibilityAddTraits(model.tab == tab ? .isSelected : [])
    }

    @ViewBuilder private var recordPage: some View {
        if let voice = model.voice {
            page { RecordScreen(model: model, voice: voice) }.navigationTitle(voice.name)
        }
    }

    private func page(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 0) {
            banners
            content()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }

    private var voiceName: some View {
        Button { model.showingMenu = true } label: {
            HStack(spacing: 5) {
                Text(model.speaker?.name ?? "Vocula").font(.headline).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(Theme.muted)
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Voice: \(model.speaker?.name ?? "none"). Voices and settings")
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
}
