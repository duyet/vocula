import SwiftUI

/// Type, and hear it. The voice is on top, and its words light up as they are said.
/// On an iPhone the box is at the bottom, under the thumb. A larger screen keeps everything together
/// in the middle, and moves the box down once there is a clip to show.
struct SpeakScreen: View {
    @Bindable var model: AppModel
    @FocusState private var typing: Bool

    #if os(macOS)
    private let roomy = true
    private let corner: CGFloat = 20
    #else
    private var roomy: Bool { model.wide }
    private let corner: CGFloat = 28
    #endif
    private var ready: Bool { model.speaker?.ready == true }
    private var together: Bool { roomy && model.onStage == nil }
    /// One's own voice has its samples and a way to improve it under the box. The built-in one has neither.
    private var own: Voice? { model.ownVoice }

    var body: some View {
        VStack(spacing: 0) {
            if together {
                Spacer(minLength: 12).frame(maxHeight: model.earlier.isEmpty ? .infinity : 40)
                opening.padding(.horizontal, 20).padding(.bottom, 20)
            } else {
                page
            }
            if ready { composer }  // The same box in either place, so it moves and keeps what is typed.
            if together { below }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(Theme.move, value: together)
        .animation(Theme.move, value: typing)
        .animation(Theme.move, value: model.onStage?.id)
        .animation(Theme.move, value: model.earlier.map(\.id))
    }

    /// Everything above the box.
    private var page: some View {
        GeometryReader { space in
            ScrollView {
                VStack(spacing: 20) {
                    if let turn = model.onStage {
                        orb(min(roomy ? 120 : 150, max(72, space.size.height * 0.3)))
                        StageView(model: model, turn: turn) { typing = true }
                            .id(turn.id)
                            .transition(.opacity.combined(with: .offset(y: 24)))
                    } else {
                        opening
                        if ready, !typing, own == nil { ideas }
                    }
                    if let own, !typing { VoiceCard(model: model, voice: own) }
                    if model.onStage != nil || !typing { ClipList(model: model) }
                }
                .frame(maxWidth: 600)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: model.earlier.isEmpty ? space.size.height : nil)
            }
            #if os(iOS)
            .scrollDismissesKeyboard(.interactively)
            #endif
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// What is under the box while it is in the middle.
    @ViewBuilder private var below: some View {
        if ready || own != nil {
            ScrollView {
                VStack(spacing: 20) {
                    if let own { VoiceCard(model: model, voice: own) } else { ideas }
                    ClipList(model: model)
                }
                .frame(maxWidth: 600)
                .padding(.horizontal, 20).padding(.vertical, 12)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        } else {
            Spacer(minLength: 12)
        }
    }

    private func orb(_ size: CGFloat) -> some View {
        VoiceOrb(
            palette: model.palette(of: model.speaker), form: ready ? 1 : 0,
            active: model.onStage?.sounding == true, level: model.player.level(at:))
            .frame(width: size, height: size)
    }

    // MARK: Nothing said yet

    private var opening: some View {
        VStack(spacing: 16) {
            orb(typing && !roomy ? 64 : 124)
            invitation
        }
    }

    @ViewBuilder private var invitation: some View {
        if let speaker = model.speaker, speaker.ready {
            title("What should \(model.standalone ? "your \(device)" : speaker.name) say?")
        } else if let speaker = model.speaker {
            title("\(speaker.name) needs one clean reading")
            Button("Add audio", systemImage: "mic.fill", action: model.addAudio).buttonStyle(Pill(prominent: true))
        } else {
            #if os(iOS)
            if model.loading {
                ForkMark(size: 40, humming: true).frame(width: 60, height: 56)
                Text("Connecting to your Mac…").foregroundStyle(Theme.muted)
            } else if !model.unreachable && !model.unpaired {
                title("Make your voice")
                Text("Read one text aloud. Voices made on your Mac appear here too.")
                    .foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                Button("New voice", systemImage: "plus") { model.beginNewVoice() }.buttonStyle(Pill(prominent: true))
            }
            #endif
        }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(Theme.display(26)).tracking(-0.5).multilineTextAlignment(.center)
    }

    /// Something to try, until there are clips of one's own.
    @ViewBuilder private var ideas: some View {
        if model.earlier.isEmpty {
            VStack(spacing: 8) {
                ForEach(model.suggestions, id: \.self) { line in
                    Button { model.say(line) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "play.circle.fill").font(.title3).symbolRenderingMode(.hierarchical)
                                .foregroundStyle(Theme.accentText)
                            Text(line).font(.callout).multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
                        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line))
                        .contentShape(RoundedRectangle(cornerRadius: 18))
                    }
                    .buttonStyle(Press())
                    .disabled(model.generating)
                }
            }
        }
    }

    // MARK: The box

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(model.dictating ? "Listening…" : "Type what you want to hear", text: $model.text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(typing || roomy ? .title3 : .body)
                .lineLimit((typing || roomy ? 2 : 1)...(typing ? 9 : 5))
                .focused($typing)
                .accessibilityIdentifier("words")
                #if os(macOS)
                .onSubmit { model.send() }
                .help("Press ⌥Return for a new line")
                #endif
                .padding(.horizontal, 6)
                .padding(.top, 4)
            if model.takesStyle, model.writingStyle {
                TextField("Calm, a bit slower", text: $model.style)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 12).frame(minHeight: 36)
                    .background(Theme.bubble, in: RoundedRectangle(cornerRadius: 12))
                    .transition(.opacity)
            }
            if model.takesStyle, !model.style.isEmpty { aside("With a style, it may sound a little less like you.") }
            if let note = model.note, model.text.isEmpty { aside(note) }
            #if os(iOS)
            if model.unlock.limited { freeClips }
            #endif
            tools
        }
        .padding(10)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: corner))
        .overlay(RoundedRectangle(cornerRadius: corner).stroke(typing ? Theme.accent : Theme.line))
        .shadow(color: .black.opacity(0.07), radius: 18, y: 8)
        .frame(maxWidth: 640)
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 12)
        .animation(Theme.move, value: model.writingStyle)
    }

    private func aside(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(Theme.muted).padding(.horizontal, 6).transition(.opacity)
    }

    #if os(iOS)
    private var freeClips: some View {
        let left = model.unlock.left
        return Button { model.showingUnlock = true } label: {
            Text(left == 0 ? "No free clips left today" : "\(left) of \(FreeClips.daily) free clips left today")
                .contentTransition(.numericText())
        }
        .font(.footnote).linkStyle()
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.vertical, -8)  // It stays tall enough to tap, without holding the box open.
        .animation(Theme.move, value: left)
    }
    #endif

    /// With fewer words where they do not all fit.
    private var tools: some View {
        ViewThatFits(in: .horizontal) {
            tools(short: false)
            tools(short: true)
        }
    }

    private func tools(short: Bool) -> some View {
        HStack(spacing: 0) {
            LanguageMenu(languages: model.languages, selected: model.textLanguage, short: short) { model.spoken = $0 }
            if model.takesStyle { StyleMenu(model: model, short: short) }
            Button {
                model.dictating ? model.stopRecording() : model.startRecording(for: .dictation)
            } label: {
                Tool(symbol: model.dictating ? "stop.fill" : "mic", color: model.dictating ? Theme.record : Theme.ink)
                    .symbolEffect(.pulse, isActive: model.dictating)
            }
            .buttonStyle(Press())
            .help(model.dictating ? "Stop dictating" : "Dictate")
            .accessibilityLabel(model.dictating ? "Stop dictating" : "Dictate")
            .disabled(model.generating)
            if model.canSurprise {
                Button(action: model.surprise) { Tool(symbol: "shuffle") }
                    .buttonStyle(Press()).help("Surprise me").accessibilityLabel("Surprise me")
            }
            Spacer(minLength: 6)
            speak
        }
    }

    private var speak: some View {
        Button {
            if model.generating {
                Task { await model.cancel() }
            } else {
                typing = false
                model.send()
            }
        } label: {
            Label(model.generating ? "Stop" : "Speak", systemImage: model.generating ? "stop.fill" : "play.fill")
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(Pill(prominent: true, wide: false))
        .accessibilityLabel(model.generating ? "Stop after this sentence" : "Speak")
        .accessibilityIdentifier("speak")  // An iPad has a page named Speak too.
        .disabled(!model.generating && (
            model.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.recording || model.finishingDictation))
    }
}

/// The clip on screen: its words, then play, share and effects.
private struct StageView: View {
    let model: AppModel
    let turn: Turn
    let edit: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            words
                .font(Theme.display(words.size))
                .tracking(-0.4)
                .lineSpacing(3)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .onTapGesture(perform: change)
                .help("Click to put the words back in the box")
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Puts the words back in the box, to change them")
            if !turn.finished {
                #if os(macOS)
                if model.download != nil { DownloadNotice(model: model) } else { stage }
                #else
                stage
                #endif
            }
            if let error = turn.error {
                Text(error).font(.callout).foregroundStyle(Theme.record).textSelection(.enabled)
            }
            if !turn.peaks.isEmpty {
                ClipControls(model: model, turn: turn).transition(.opacity.combined(with: .offset(y: 16)))
            }
        }
        .animation(Theme.move, value: turn.peaks.isEmpty)
        .animation(Theme.move, value: turn.finished)
    }

    private var stage: some View {
        HStack(spacing: 10) {
            ForkMark(size: 24, humming: true).frame(width: 30, height: 30)
            Text(model.stage)
        }
        .font(.subheadline).foregroundStyle(Theme.muted)
        .transition(.opacity)
    }

    /// Never over what the person has typed since.
    private func change() {
        guard turn.finished, model.text.isEmpty else { return }
        model.edit(turn)
        edit()
    }

    private var words: SpokenWords { SpokenWords(turn: turn, began: model.player.began) }
}
