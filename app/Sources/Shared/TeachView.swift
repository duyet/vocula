import SwiftUI

struct TeachView: View {
    @Bindable var model: AppModel
    let voice: Voice

    private var reference: [Take] {
        (voice.reference[model.language] ?? voice.reference[""] ?? []).compactMap { id in voice.takes.first { $0.id == id } }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                reader
                used
                takes
            }
            .frame(maxWidth: 680)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
    }

    private var reader: some View {
        VStack(spacing: 16) {
            HStack {
                if !model.lines.isEmpty {
                    Text("Line \(model.lineIndex + 1) of \(model.lines.count)").foregroundStyle(Theme.muted)
                    Button("Skip") { model.skipLine() }.linkStyle().disabled(model.recording)
                }
                Spacer()
                LanguageMenu(languages: model.languages, selected: model.language, offersAuto: true) {
                    model.choose(language: $0)
                }
                .disabled(model.recording || model.transcribing)
            }
            SpeechModelNotice(model: model)
            if let pending = model.pending, pending.voice == model.selection {
                review
            } else if model.lines.isEmpty {
                freeSpeech
            } else {
                line
            }
            Waveform(levels: model.levels)
            Circle()
                .fill(Theme.accent)
                .frame(width: 68, height: 68)
                .overlay(Image(systemName: "mic.fill").font(.title2).foregroundStyle(.white))
                .background(
                    Circle().fill(Theme.accent.opacity(0.18))
                        .frame(width: 68, height: 68)
                        .scaleEffect(model.recording ? 1.2 + CGFloat(model.levels.last ?? 0) * 0.5 : 1))
                .animation(.easeOut(duration: 0.1), value: model.levels)
                .holdToRecord(start: { model.startRecording() }, stop: model.stopRecording)
                .accessibilityLabel(model.recording ? "Stop recording" : "Record")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { model.recording ? model.stopRecording() : model.startRecording() }
            Text(hint).font(.callout).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
        }
    }

    /// No set line: the words appear as they are said.
    private var freeSpeech: some View {
        VStack(spacing: 12) {
            Text("Say anything for a few seconds.").font(Theme.serif(28)).multilineTextAlignment(.center)
            Text(model.heard.isEmpty ? " " : model.heard)
                .font(Theme.serif(18))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 52)
                .animation(.easeInOut(duration: 0.18), value: model.heard)
            Text(status).font(.caption).foregroundStyle(Theme.muted)
        }
    }

    private var status: String {
        guard model.recording else { return " " }
        let language = model.heardLanguage.map { Language.name($0) + " · " } ?? ""
        return language + "\(model.secondsLeft ?? 0) s left"
    }

    /// A free take is saved only once its words are right, because the voice model learns from them.
    @ViewBuilder private var review: some View {
        if let pending = model.pending {
            VStack(spacing: 12) {
                Text("Check the words before saving.").foregroundStyle(Theme.muted)
                TextField(
                    "Type what you said",
                    text: Binding(get: { model.pending?.text ?? "" }, set: { model.pending?.text = $0 }),
                    axis: .vertical
                )
                .textFieldStyle(.roundedBorder)
                .font(Theme.serif(18))
                .lineLimit(2...6)
                HStack {
                    LanguageMenu(languages: model.languages, selected: pending.language) { code in
                        Task { await model.relisten(in: code) }
                    }
                    Spacer()
                    Button("Discard") { model.pending = nil }.linkStyle()
                    Button("Save take") { model.savePending() }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.accent)
                        .disabled(pending.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.transcribing)
                }
            }
        }
    }

    /// The line, with words lighting up as they are heard.
    private var line: some View {
        let heard = model.wordsHeard
        return model.line.split(separator: " ").enumerated()
            .reduce(Text("")) { text, word in
                let lit = !model.recording || !model.liveWords || word.offset < heard
                return text + Text((word.offset == 0 ? "" : " ") + word.element)
                    .foregroundColor(lit ? Theme.ink : Theme.muted.opacity(0.45))
            }
            .font(Theme.serif(28))
            .multilineTextAlignment(.center)
            .lineSpacing(5)
            .contentTransition(.opacity)
            .animation(.easeInOut(duration: 0.18), value: heard)
            .frame(minHeight: 78)
    }

    private var hint: String {
        if model.transcribing { return model.liveStatus ?? "Writing down what you said…" }
        if model.recording {
            if let status = model.liveStatus { return status }
            if model.liveWords { return "Listening… let go to save" }
            #if os(macOS)
            if model.speechReady { return "Listening… let go to save" }
            #endif
            return model.speechReady ? "Recording… words appear when you let go" : "Recording… let go to save"
        }
        #if os(macOS)
        return model.note ?? "Hold the microphone, or ⌃⌥R from any app."
        #else
        return model.note ?? "Hold the microphone and read the line."
        #endif
    }

    @ViewBuilder private var used: some View {
        let seconds = reference.reduce(0) { $0 + $1.quality.seconds }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("What the model hears").font(Theme.serif(16))
                    Text(reference.isEmpty
                        ? "Nothing yet. Record one line."
                        : String(format: "%.1f s of about 12 s used · %.1f clean seconds recorded", seconds, voice.cleanSeconds))
                        .font(.caption).foregroundStyle(Theme.muted)
                }
                Spacer()
                Button("Hear a test sentence") { model.hearTest() }.disabled(!voice.ready || model.generating)
            }
            GeometryReader { space in
                HStack(spacing: 3) {
                    ForEach(reference) { take in
                        Text(String(format: "%.1f s", take.quality.seconds))
                            .font(.caption.monospacedDigit()).foregroundStyle(.white)
                            .frame(width: max(34, (space.size.width - 40) * take.quality.seconds / max(seconds, 12)), height: 26)
                            .background(Theme.accent.opacity(0.85), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(Theme.bubble, in: RoundedRectangle(cornerRadius: 6))  // The 12 s to fill.
                .animation(.snappy, value: reference.map(\.id))
            }
            .frame(height: 26)
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
    }

    private var takes: some View {
        VStack(spacing: 0) {
            ForEach(voice.takes.reversed()) { take in
                HStack(spacing: 8) {
                    IconButton(symbol: "play.fill", label: "Play take") { model.playTake(take.path) }
                    let used = reference.contains(where: { $0.id == take.id })
                    VStack(alignment: .leading) {
                        #if os(macOS)
                        Text(take.transcript).lineLimit(1)
                        #else
                        Text(take.transcript).lineLimit(2)
                        #endif
                        if let issue = take.quality.issue {
                            Text(issue).font(.caption).foregroundStyle(Theme.accent)
                        }
                        #if os(iOS)
                        if used { Text("in reference").font(.caption).foregroundStyle(Theme.muted) }
                        #endif
                    }
                    Spacer()
                    #if os(macOS)
                    if used { Text("in reference").font(.caption).foregroundStyle(Theme.muted) }
                    #endif
                    Text("\(take.quality.score)").font(.callout.monospacedDigit()).help("Take quality out of 100")
                    IconButton(symbol: "arrow.counterclockwise", label: "Record this line again") { model.redo(take) }
                    IconButton(symbol: "trash", label: "Delete take") { Task { await model.delete(take) } }
                }
                .padding(.vertical, 5)
                Divider()
            }
        }
    }
}

extension View {
    /// Record for as long as the finger or mouse button stays down.
    func holdToRecord(start: @escaping () -> Void, stop: @escaping () -> Void) -> some View {
        #if os(macOS)
        // Only the press itself starts: a mouse that moves after the time limit must not record again.
        gesture(DragGesture(minimumDistance: 0).onChanged { if $0.translation == .zero { start() } }.onEnded { _ in stop() })
        #else
        // Unlike a drag, this also reports the release when scrolling takes the touch over.
        onLongPressGesture(minimumDuration: .infinity, maximumDistance: .infinity, perform: {}) { pressing in
            pressing ? start() : stop()
        }
        #endif
    }
}
