import SwiftUI

/// The voices beside the page of the one that is chosen, which has two sides: speaking, and its recordings.
struct RootView: View {
    @Bindable var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var still
    @Namespace private var list

    var body: some View {
        ZStack {
            Theme.background
            if model.welcoming {
                Welcome(model: model).transition(.opacity)
            } else if let setup = model.setup {
                SetupView(model: model, setup: setup)
            } else {
                HStack(spacing: 0) {
                    sidebar
                    main.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
            if model.opening, !still { strike.transition(.opacity) }
        }
        .animation(Theme.move, value: model.welcoming)
        .foregroundStyle(Theme.ink)
        .tint(Theme.accent)
        .ignoresSafeArea()
        .task { await model.load() }
        .sheet(isPresented: $model.showingSettings) { SettingsView(model: model) }
        .alert(
            "Delete “\(model.doomed?.name ?? "")”?",
            isPresented: Binding(get: { model.deleting != nil }, set: { if !$0 { model.deleting = nil } }),
            presenting: model.deleting
        ) { id in
            Button("Delete", role: .destructive) { Task { await model.deleteVoice(id) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(model.belongings)
        }
    }

    /// The mark is struck once, and rings on while the first screen appears under it.
    private var strike: some View {
        ForkMark(size: 150, rings: true)
            .background(Theme.background)
            .allowsHitTesting(false)
            .task {
                try? await Task.sleep(for: .milliseconds(650))
                withAnimation(.easeOut(duration: 0.45)) { model.opening = false }
            }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Voices").font(.callout.weight(.semibold)).foregroundStyle(Theme.muted)
                Spacer()
                IconButton(symbol: "plus", label: "New voice") { model.beginNewVoice() }
            }
            .padding(.leading, 9)
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(model.voices) { voice in
                        row(voice, chosen: !model.browsing && !model.creating && voice.id == model.selection) { model.open(voice) }
                            .contextMenu { Button("Delete voice…", role: .destructive) { model.deleting = voice.id } }
                    }
                    if model.creating { row(.new(model.newName), chosen: !model.browsing) { model.browsing = false } }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            place("Models", "cube", chosen: model.browsing) { model.openModels() }
            place("Settings", "gearshape") { Task { await model.showSettings() } }
        }
        .padding(8)
        .padding(.top, 36)  // Clear the window buttons.
        .frame(width: 196)
        .background(Theme.sidebar, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
        .padding([.leading, .vertical], 4)  // The window buttons then sit evenly inside the corner.
        .animation(Theme.move, value: model.creating)
        .animation(Theme.move, value: model.selection)
        .animation(Theme.move, value: model.browsing)
    }

    private func place(_ title: String, _ symbol: String, chosen: Bool = false, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 8) {
                Image(systemName: symbol).frame(width: 20)
                Text(title).fontWeight(chosen ? .semibold : .regular)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9).frame(height: 32)
            .background { if chosen { marker } }
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    /// Behind the page that is open.
    private var marker: some View {
        RoundedRectangle(cornerRadius: 10).fill(Theme.selected).matchedGeometryEffect(id: "chosen", in: list)
    }

    private func row(_ voice: Voice, chosen: Bool, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 9) {
                VoiceDot(palette: model.palette(of: voice), size: 22)
                Text(voice.name).fontWeight(chosen ? .semibold : .regular).lineLimit(1)
                Spacer(minLength: 4)
                Text("\(Int(voice.cleanSeconds)) s").font(.subheadline).monospacedDigit().foregroundStyle(Theme.muted).fixedSize()
            }
            .padding(.horizontal, 8)
            .frame(height: 36)
            .background { if chosen { marker } }
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .help(Amount(voice).advice)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    // MARK: Page

    private var main: some View {
        VStack(spacing: 0) {
            Group {
                if model.browsing { ModelsHeader(model: model) } else { voiceHeader }
            }
            .padding(.horizontal, 20)
            .frame(height: 52)
            banners
            if model.browsing {
                ModelsView(model: model)
            } else if model.tab == .teach, let voice = model.taught {
                AddAudioView(model: model, voice: voice)
            } else if model.voice != nil {
                SpeakScreen(model: model)
            } else {
                starting
            }
        }
    }

    private var voiceHeader: some View {
        ZStack {
            if model.voice != nil, !model.creating { PagePicker(model: model) }
            HStack {
                Text(model.taught?.name ?? "Vocula").font(.title3.weight(.semibold)).lineLimit(1)
                    .frame(maxWidth: 180, alignment: .leading)
                Spacer()
            }
        }
    }

    @ViewBuilder private var banners: some View {
        if let error = model.error {
            Banner(text: error, action: "Try again", run: { Task { await model.load() } })
        }
        if model.micDenied {
            Banner(
                text: "The microphone is off for Vocula. You can still upload files.",
                action: "Open Settings", run: model.openSettings)
        }
        if !model.unsent.isEmpty && !model.sending {
            Banner(text: "Your last take was not saved.", action: "Save again", run: model.sendTake)
        }
        UpdateBanner(model: model)
    }

    private var starting: some View {
        VStack(spacing: 16) {
            ForkMark(size: 40, humming: model.error == nil).frame(width: 60, height: 56)
            Text(model.error == nil ? "Starting the speech engine…" : "The speech engine is not running.")
                .foregroundStyle(Theme.muted)
        }
        .frame(maxHeight: .infinity)
    }
}
