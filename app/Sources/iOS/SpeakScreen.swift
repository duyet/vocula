import SwiftUI

/// Type, and hear it. The voice fills the screen, and its words light up as they are said.
struct SpeakScreen: View {
    @Bindable var model: AppModel
    @FocusState private var typing: Bool
    @State private var options = false
    private let device = UIDevice.current.model

    var body: some View {
        GeometryReader { space in
            ScrollView {
                VStack(spacing: 20) {
                    orb.frame(width: orbSize(space.size), height: orbSize(space.size))
                    if let turn = model.onStage {
                        StageView(model: model, turn: turn) { typing = true }
                    } else {
                        invitation
                    }
                    if !model.earlier.isEmpty { earlier }
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: model.earlier.isEmpty ? space.size.height : nil)
                .animation(Theme.move, value: model.onStage?.id)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { if model.speaker?.ready == true { composer } }
        .animation(Theme.move, value: typing)
    }

    private func orbSize(_ space: CGSize) -> CGFloat {
        min(model.onStage == nil ? 230 : 200, max(96, space.height * 0.36))
    }

    private var orb: some View {
        VoiceOrb(
            palette: model.palette(of: model.speaker), form: model.speaker?.ready == true ? 1 : 0,
            active: model.onStage?.sounding == true, level: model.player.level(at:))
    }

    // MARK: Nothing said yet

    @ViewBuilder private var invitation: some View {
        if let speaker = model.speaker, speaker.ready {
            VStack(spacing: 18) {
                title("What should \(model.standalone ? "your \(device)" : speaker.name) say?")
                VStack(spacing: 8) {
                    ForEach(model.suggestions, id: \.self) { line in
                        Button { model.say(line) } label: { suggestion(line) }.buttonStyle(Press())
                    }
                }
            }
        } else if let speaker = model.speaker {
            VStack(spacing: 16) {
                title("\(speaker.name) needs one clean line")
                Button("Add audio", systemImage: "mic.fill", action: model.addAudio).buttonStyle(Pill(prominent: true))
            }
        } else if model.loading {
            VStack(spacing: 16) {
                ForkMark(size: 40, humming: true).frame(width: 60, height: 56)
                Text("Connecting to your Mac…").foregroundStyle(Theme.muted)
            }
        } else if !model.unreachable && !model.unpaired {
            VStack(spacing: 16) {
                title("Make your voice")
                Text("Read one line aloud. Voices made on your Mac appear here too.")
                    .foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                Button("New voice", systemImage: "plus") { model.beginNewVoice() }.buttonStyle(Pill(prominent: true))
            }
        }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(Theme.display(28)).tracking(-0.5).multilineTextAlignment(.center)
    }

    private func suggestion(_ line: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "play.fill").font(.footnote).foregroundStyle(Theme.accentText)
            Text(line).font(.callout).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(minHeight: 48)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20))
        .contentShape(RoundedRectangle(cornerRadius: 20))
    }

    // MARK: Earlier clips

    private var earlier: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Earlier").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted).padding(.bottom, 4)
            ForEach(model.earlier) { turn in
                Button { model.play(turn) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "play.fill").font(.footnote).foregroundStyle(Theme.accentText)
                        Text(turn.text).font(.callout).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        if let duration = turn.duration {
                            Text("\(duration, specifier: "%.1f") s").font(.footnote).monospacedDigit().foregroundStyle(Theme.muted)
                        }
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(Press())
                .disabled(turn.clips.isEmpty)
            }
        }
        .padding(.top, 20)
    }

    // MARK: The box

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(
                model.dictating ? "Listening…" : "Type what you want to hear", text: $model.text, axis: .vertical)
                .lineLimit(1...5)
                .focused($typing)
                .padding(.horizontal, 6)
                .padding(.top, 4)
            if let note = model.note, model.text.isEmpty {
                Text(note).font(.footnote).foregroundStyle(Theme.muted).padding(.horizontal, 6)
            }
            if options { choices.transition(.opacity) }
            HStack(spacing: 2) {
                Button { options.toggle() } label: {
                    HStack(spacing: 4) {
                        Text("Options")
                        Image(systemName: "chevron.down").font(.caption.weight(.semibold)).rotationEffect(.degrees(options ? 180 : 0))
                    }
                    .font(.subheadline).foregroundStyle(Theme.muted)
                    .padding(.horizontal, 6).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(Press())
                .accessibilityValue(options ? "Open" : "Closed")
                round(
                    model.dictating ? "stop.fill" : "mic", model.dictating ? "Stop dictating" : "Dictate",
                    color: model.dictating ? Theme.record : Theme.ink
                ) {
                    model.dictating ? model.stopRecording() : model.startRecording(for: .dictation)
                }
                .symbolEffect(.pulse, isActive: model.dictating)
                Spacer(minLength: 8)
                speak
            }
        }
        .padding(10)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 28))
        .overlay(RoundedRectangle(cornerRadius: 28).stroke(typing ? Theme.accent : Theme.line))
        .shadow(color: .black.opacity(0.07), radius: 18, y: 8)
        .frame(maxWidth: 620)
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
        .animation(Theme.move, value: options)
    }

    /// What is not needed every time.
    private var choices: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Language")
                Spacer()
                LanguageMenu(languages: model.languages, selected: model.textLanguage) { model.spoken = $0 }
            }
            .frame(minHeight: 44)
            if !model.standalone {  // The built-in voice takes no style direction.
                TextField("Style, for example: calm, a bit slower", text: $model.style)
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .background(Theme.bubble, in: RoundedRectangle(cornerRadius: 12))
                Text("With a style, cloning skips your transcripts and may sound less like you.")
                    .font(.footnote).foregroundStyle(Theme.muted)
            }
            if model.canSurprise { Button("Surprise me", systemImage: "shuffle", action: model.surprise).linkStyle() }
        }
        .font(.subheadline)
        .padding(.horizontal, 6)
    }

    private func round(_ symbol: String, _ label: String, color: Color = Theme.ink, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol).font(.body.weight(.medium)).foregroundStyle(color)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44).contentShape(Circle())
        }
        .buttonStyle(Press())
        .accessibilityLabel(label)
    }

    private var speak: some View {
        Button(model.generating ? "Stop" : "Speak", systemImage: model.generating ? "stop.fill" : "play.fill") {
            if model.generating {
                Task { await model.cancel() }
            } else {
                typing = false
                model.send()
            }
        }
        .buttonStyle(Pill(prominent: true, wide: false))
        .contentTransition(.symbolEffect(.replace))
        .disabled(!model.generating && (
            model.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.recording || model.finishingDictation))
    }
}

/// The clip on screen: its words, then play, effects and export.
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
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Puts the words back in the box, to change them")
            if !turn.finished {
                HStack(spacing: 10) {
                    ForkMark(size: 24, humming: true).frame(width: 30, height: 30)
                    Text(model.stage)
                }
                .font(.subheadline).foregroundStyle(Theme.muted)
                .transition(.opacity)
            }
            if let error = turn.error {
                Text(error).font(.callout).foregroundStyle(Theme.record).textSelection(.enabled)
            }
            if !turn.clips.isEmpty { ClipControls(model: model, turn: turn).transition(.opacity.combined(with: .offset(y: 16))) }
        }
        .animation(Theme.move, value: turn.clips.isEmpty)
        .animation(Theme.move, value: turn.finished)
    }

    /// Never over what the person has typed since.
    private func change() {
        guard turn.finished, model.text.isEmpty else { return }
        model.edit(turn)
        edit()
    }

    private var words: SpokenWords { SpokenWords(turn: turn, began: model.player.began) }
}

/// A clip's words, dark once said. Drawn again when a word starts, not on every frame.
private struct SpokenWords: View {
    let turn: Turn
    let began: Date?

    /// Short text is large, and a long one still fits beside the controls.
    var size: CGFloat { turn.text.count < 90 ? 28 : turn.text.count < 220 ? 22 : 17 }

    var body: some View {
        if let playing = turn.playing, let began, turn.sounding {
            let marks = turn.marks.indices.contains(playing) ? turn.marks[playing] : []
            TimelineView(.explicit([began] + marks.map { began.addingTimeInterval($0.start) })) { moment in
                // A hair late, so that a mark's own moment counts as reached.
                let elapsed = moment.date.timeIntervalSince(began) + 0.001
                if let reading = Reading(
                    text: turn.text, sentences: turn.sentences, marks: turn.marks, sentence: playing, elapsed: elapsed) {
                    text(reading)
                } else {
                    Text(turn.text)
                }
            }
        } else {
            Text(turn.text).foregroundStyle(turn.finished ? Theme.ink : Theme.muted)
        }
    }

    private func text(_ reading: Reading) -> Text {
        func part(_ words: Substring, _ color: Color) -> AttributedString {
            var part = AttributedString(String(words))
            part.foregroundColor = color
            return part
        }
        var now = part(reading.text[reading.now], Theme.accentText)
        now.backgroundColor = Theme.accent.opacity(0.14)
        return Text(
            part(reading.text[..<reading.now.lowerBound], Theme.ink) + now
                + part(reading.text[reading.now.upperBound...], Theme.muted))
    }
}
