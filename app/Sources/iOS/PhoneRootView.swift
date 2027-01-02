import SwiftUI

struct PhoneRootView: View {
    @Bindable var model: AppModel
    @Environment(\.scenePhase) private var phase
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var opening = true

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            if model.welcoming {
                Welcome(model: model).transition(.opacity)
            } else if width == .regular {
                sideBySide
            } else {
                stacked
            }
            if opening, !still { strike.transition(.opacity) }
        }
        .animation(Theme.move, value: model.welcoming)
        .foregroundStyle(Theme.ink)
        .tint(Theme.accentText)
        .task { await model.load() }
        .onChange(of: width, initial: true) { model.wide = width == .regular }
        .onChange(of: phase) {
            if phase == .active {
                Task {
                    await model.unlock.refresh()
                    await model.unlock.load()
                }
            }
            if phase == .active && (model.unreachable || model.away) { Task { await model.load() } }
        }
        .onOpenURL { model.open($0.absoluteString) }
        .asks(model, inMenu: false)
        .sheet(isPresented: $model.showingMenu, onDismiss: closed) { MenuView(model: model).compactSheet() }
        .sheet(isPresented: $model.showingUnlock) { unlock.compactSheet() }
        .onChange(of: model.unlock.unlocked) { if model.unlock.unlocked { model.showingUnlock = false } }
    }

    private func closed() {
        model.menuPath = []
        model.comparisonHidden()
    }

    private var unlock: some View {
        NavigationStack {
            UnlockView(model: model)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Not now") { model.showingUnlock = false } }
                }
        }
        .presentationDragIndicator(.visible)
    }

    /// The mark is struck once, and rings on while the first screen appears under it.
    private var strike: some View {
        ForkMark(size: 150, rings: true)
            .background(Theme.background.ignoresSafeArea())
            .allowsHitTesting(false)
            .task {
                try? await Task.sleep(for: .milliseconds(650))
                withAnimation(.easeOut(duration: 0.45)) { opening = false }
            }
    }

    /// An iPhone: speaking is the screen, and recording is a page on top of it.
    private var stacked: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VoiceBar(model: model)
                page { SpeakScreen(model: model) }
            }
            .background(Theme.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: recording) { recordPage }
        }
    }

    private var recording: Binding<Bool> {
        Binding(get: { model.tab == .teach && model.taught != nil }, set: { if !$0 { leave() } })
    }

    private func leave() {
        model.creating = false
        model.tab = .speak
    }

    /// An iPad: the voices beside the page, as in the window on a Mac.
    private var sideBySide: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            List { VoiceRows(model: model) }
                .listStyle(.sidebar)
                .safeAreaInset(edge: .bottom) {
                    VStack(spacing: 2) {
                        place("Models", "cube", chosen: model.browsing) { model.openModels() }
                        place("Settings", "gearshape", run: model.showSettings)
                    }
                    .padding(.horizontal, 10).padding(.bottom, 8)
                }
                .navigationTitle("Vocula")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(removing: .sidebarToggle)
                .navigationSplitViewColumnWidth(248)
        } detail: {
            if model.browsing {
                models
            } else {
                NavigationStack {
                    Group {
                        if model.tab == .teach, model.taught != nil {
                            recordPage
                        } else {
                            page { SpeakScreen(model: model) }.navigationTitle(model.speaker?.name ?? "Vocula")
                        }
                    }
                    .toolbar { if choosesPage { ToolbarItem(placement: .principal) { PagePicker(model: model) } } }
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
    }

    private func place(_ title: String, _ symbol: String, chosen: Bool = false, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Label(title, systemImage: symbol).fontWeight(chosen ? .semibold : .regular)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.horizontal, 14)
                .background(chosen ? Theme.ink.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
        }
        .foregroundStyle(Theme.ink)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private var models: some View {
        NavigationStack(path: $model.modelsPath) {
            ModelsScreen(model: model, page: .list)
                .toolbar {
                    if model.offersComparison {
                        ToolbarItem(placement: .primaryAction) {
                            Button("Compare in my voice") { model.beginComparison() }
                                .buttonStyle(.borderedProminent).tint(Theme.accent).foregroundStyle(Theme.onAccent)
                        }
                    }
                }
                .navigationDestination(for: ModelsPage.self) { ModelsScreen(model: model, page: $0) }
        }
    }

    /// Without a Mac a voice has only its recordings, and the built-in one has none.
    private var choosesPage: Bool { !model.standalone && model.voice != nil && !model.creating }

    @ViewBuilder private var recordPage: some View {
        if let voice = model.taught {
            page { RecordScreen(model: model, voice: voice) }
                .navigationTitle(model.creating ? "New voice" : voice.name)
                .toolbar {
                    if !model.creating {
                        ToolbarItem(placement: .primaryAction) {
                            Menu {
                                Button("Delete voice…", systemImage: "trash", role: .destructive) { model.deleting = voice.id }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                            }
                            .accessibilityLabel("Voice options")
                        }
                    }
                }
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

    @ViewBuilder private var banners: some View {
        if model.unpaired {
            Banner(
                text: "Your Mac no longer accepts this \(device).", action: "Pair again", run: model.showMac,
                second: ("Use without a Mac", model.unpair))
        } else if model.unreachable {
            Banner(
                text: "Can't reach your Mac.", action: "Try again", run: { Task { await model.load() } })
        } else if model.away {
            Banner(
                text: "Your Mac is away, so this \(device) works on its own. Keep the Mac awake with Vocula running, on the same Wi-Fi, and allow Local Network.",
                action: model.loading ? "Looking…" : "Try again", run: { Task { await model.load() } },
                second: ("Open Settings", model.openSettings))
        } else if model.offersMove {
            Banner(
                text: "\(model.recordingsHere) on this \(device) can move to your Mac, to copy your voice from.",
                action: model.movingTakes ? "Moving…" : "Move",
                run: { Task { await model.moveTakes() } },
                second: ("Not now", { model.offersMove = false }), symbol: "laptopcomputer.and.arrow.down")
        }
        if let error = model.error {
            Banner(text: error, action: "Try again", run: { Task { await model.load() } })
        }
        if model.micDenied {
            Banner(text: "The microphone is off for Vocula. You can still upload files.", action: "Open Settings", run: model.openSettings)
        }
        if !model.sendable.isEmpty && !model.sending {
            Banner(
                text: model.standalone ? "Your last take was not saved." : "Your last take was not sent.",
                action: model.standalone ? "Save again" : "Send again", run: model.sendTake)
        }
        UpdateBanner(model: model)
    }
}

private extension View {
    /// No larger than a form on an iPad, where a full sheet would be mostly empty.
    @ViewBuilder func compactSheet() -> some View {
        if #available(iOS 18, *) { presentationSizing(.form) } else { self }
    }
}
