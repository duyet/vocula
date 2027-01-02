import SwiftUI

/// Everything is in the sidebar: the two things to do, the voices, and Settings at the bottom.
struct RootView: View {
    @Bindable var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ZStack {
            Theme.background
            if let setup = model.setup {
                SetupView(model: model, setup: setup)
            } else {
                HStack(spacing: 0) {
                    sidebar
                    main.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
            if model.opening, !still { strike.transition(.opacity) }
        }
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
            Text(model.doomed?.belongings ?? "")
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
            place("Speak", "text.alignleft", open: model.tab == .speak && model.voice != nil) {
                model.creating = false
                model.tab = .speak
            }
            .disabled(model.voice == nil)
            place("Add audio", "mic", open: model.tab == .teach) {
                if model.voice == nil { model.beginNewVoice() } else { model.addAudio() }
            }
            HStack {
                Text("Voices").font(.callout.weight(.semibold)).foregroundStyle(Theme.muted)
                Spacer()
                IconButton(symbol: "plus", label: "New voice") { model.beginNewVoice() }
            }
            .padding(.leading, 9).padding(.top, 12)
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(model.voices) { voice in
                        row(voice, chosen: !model.creating && voice.id == model.selection) { model.open(voice) }
                            .contextMenu { Button("Delete voice…", role: .destructive) { model.deleting = voice.id } }
                    }
                    if model.creating { row(.new(model.newName), chosen: true) {} }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            place("Settings", "gearshape", open: false) { Task { await model.showSettings() } }
        }
        .padding(8)
        .padding(.top, 36)  // Clear the window buttons.
        .frame(width: 224)
        .background(Theme.sidebar, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
        .padding([.leading, .vertical], 4)  // The window buttons then sit evenly inside the corner.
        .animation(Theme.move, value: model.creating)
    }

    private func place(_ title: String, _ symbol: String, open: Bool, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 8) {
                Image(systemName: symbol).frame(width: 18)
                Text(title)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .frame(height: 32)
            .background(open ? Theme.selected : .clear, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .accessibilityAddTraits(open ? .isSelected : [])
    }

    private func row(_ voice: Voice, chosen: Bool, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 8) {
                VoiceDot(palette: model.palette(of: voice), size: 20)
                Text(voice.name).lineLimit(1)
                Spacer(minLength: 4)
                Text(voice.amount).font(.subheadline).monospacedDigit()
                    .foregroundStyle(chosen ? Theme.onAccent : Theme.muted).fixedSize()
            }
            .foregroundStyle(chosen ? Theme.onAccent : Theme.ink)
            .padding(.horizontal, 9)
            .frame(height: 32)
            .background(chosen ? Theme.accent : .clear, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    // MARK: Page

    private var main: some View {
        VStack(spacing: 0) {
            HStack {
                Text(model.taught?.name ?? "Vocula").font(.title3.weight(.semibold)).lineLimit(1)
                Spacer()
                if model.tab == .teach, model.taught != nil {
                    LanguageMenu(languages: model.languages, selected: model.language, offersAuto: model.offersAuto) {
                        model.choose(language: $0)
                    }
                    .disabled(model.recording || model.transcribing || model.pending != nil)
                }
            }
            .padding(.horizontal, 24)
            .frame(height: 52)
            banners
            if model.tab == .teach, let voice = model.taught {
                AddAudioView(model: model, voice: voice)
            } else if let voice = model.voice {
                SpeakView(model: model, voice: voice)
            } else {
                starting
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
