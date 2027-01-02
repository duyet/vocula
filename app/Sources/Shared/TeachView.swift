import SwiftUI

struct TeachView: View {
    @Bindable var model: AppModel
    let voice: Voice

    private var reference: [Take] {
        (voice.reference[model.language] ?? voice.reference[""] ?? []).compactMap { id in voice.takes.first { $0.id == id } }
    }

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var width
    private var narrow: Bool { width == .compact }
    #else
    private var narrow: Bool { false }
    #endif

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                VStack(spacing: 10) {
                    add
                    if let note = model.uploadNote, note.voice == voice.id { uploaded(note) }
                }
                #if os(iOS)
                if model.standalone { macNote } else { used }
                #else
                used
                #endif
                takes
            }
            .frame(maxWidth: 760)
            .padding(narrow ? 16 : 24)
            .frame(maxWidth: .infinity)
        }
        .fileImporter(isPresented: $model.pickingFiles, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { Task { await model.addFiles(urls) } }
        }
    }

    /// The drop area or the recorder, with the meter beside it (above it on an iPhone).
    @ViewBuilder private var add: some View {
        if narrow {
            VStack(spacing: 10) {
                if !model.standalone { meter(compact: true) }
                source
                if model.standalone { meter(compact: true) }  // Only a hint there, so it comes second.
            }
        } else {
            HStack(alignment: .top, spacing: 14) {
                source
                meter(compact: false).frame(width: 232)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var source: some View {
        #if os(iOS)
        reader  // A phone has nothing to drop, so the line and the microphone are there at once.
        #else
        if model.recorderOpen {
            reader
        } else {
            DropArea(model: model, voice: voice)
        }
        #endif
    }

    private func meter(compact: Bool) -> some View {
        VoiceMeter(
            seconds: voice.cleanSeconds, pending: model.recording ? model.recorded : 0,
            minimum: voice.minSeconds ?? 5, best: voice.bestSeconds ?? 12,
            level: model.recording ? model.levels.last ?? 0 : 0, compact: compact, standalone: model.standalone)
    }

    private func uploaded(_ note: UploadNote) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(note.text).font(.callout)
            if !note.takes.isEmpty {
                Button("Remove these takes") { Task { await model.removeUploaded() } }.linkStyle().font(.callout)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.bubble, in: RoundedRectangle(cornerRadius: 12))
    }

    #if os(iOS)
    /// What the recordings are good for, said before anyone records twelve lines and expects a voice.
    private var macNote: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Your recordings stay on this \(UIDevice.current.model). Speaking in your own voice needs a Mac, and you can move them to one later.")
                .font(.callout).foregroundStyle(Theme.muted)
            Button("About your own voice") { model.showMac() }.linkStyle().font(.callout)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    #endif

    private var reader: some View {
        VStack(spacing: 14) {
            HStack {
                if !model.lines.isEmpty {
                    Text("Line \(model.lineIndex + 1) of \(model.lines.count)").foregroundStyle(Theme.muted)
                    Button("Skip") { model.skipLine() }.linkStyle().disabled(model.recording)
                }
                Spacer()
                LanguageMenu(languages: model.languages, selected: model.language, offersAuto: model.offersAuto) {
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
            Waveform(levels: model.levels, slots: narrow ? 48 : 64)  // 64 bars are wider than a small phone.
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
            HStack {
                #if os(iOS)
                if let status = model.uploading {
                    ProgressView().controlSize(.small)
                    Text(status).foregroundStyle(Theme.muted)
                } else {
                    Button("Add audio files", systemImage: "square.and.arrow.down") { model.pickingFiles = true }.linkStyle()
                }
                #else
                Button("Upload files instead") {
                    model.recorderFor = nil
                    model.pickingFiles = true
                }
                .linkStyle()
                Spacer()
                Button("Done") { model.recorderFor = nil }.linkStyle()
                #endif
            }
            .font(.callout)
            .disabled(model.recording || model.transcribing || model.pending != nil || model.uploading != nil)
            Text("Only your own voice, or someone who agreed.").font(.caption).foregroundStyle(Theme.muted)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line))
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
                .disabled(model.transcribing)
                HStack {
                    LanguageMenu(languages: model.languages, selected: pending.language) { code in
                        Task { await model.relisten(in: code) }
                    }
                    .disabled(model.transcribing)  // One request at a time, so no older answer lands last.
                    Spacer()
                    Button("Discard") { model.pending = nil }.linkStyle()
                    Button { model.savePending() } label: { Text("Save take").foregroundStyle(.white) }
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
                    .foregroundColor(lit ? Theme.ink : Theme.muted.opacity(0.8))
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
                let used = reference.contains { $0.id == take.id }
                HStack(spacing: 8) {
                    IconButton(symbol: "play.fill", label: "Play take") { model.playTake(take.path) }
                    VStack(alignment: .leading) {
                        words(of: take)
                        if let source = take.source {
                            Text(source).font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                        }
                        if let issue = take.quality.issue {
                            Text(issue).font(.caption).foregroundStyle(Theme.accent)
                        }
                        #if os(iOS)
                        Text(details(of: take, used: used)).font(.caption).foregroundStyle(Theme.muted)
                        #endif
                    }
                    Spacer()
                    #if os(macOS)
                    if used { Text("in reference").font(.caption).foregroundStyle(Theme.muted) }
                    Text("\(take.quality.score)").font(.callout.monospacedDigit()).help("Take quality out of 100")
                    IconButton(symbol: "arrow.counterclockwise", label: "Record this line again") { model.redo(take) }
                    IconButton(symbol: "trash", label: "Delete take") { Task { await model.delete(take) } }
                    #else
                    Menu {
                        Button("Correct the words", systemImage: "pencil") { model.editing = (take.id, take.transcript) }
                        Button("Record again", systemImage: "arrow.counterclockwise") { model.redo(take) }
                        Button("Delete", systemImage: "trash", role: .destructive) { Task { await model.delete(take) } }
                    } label: {
                        Image(systemName: "ellipsis").foregroundStyle(Theme.muted)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Take options")
                    #endif
                }
                .padding(.vertical, 5)
                Divider()
            }
        }
    }
}

extension TeachView {
    #if os(iOS)
    private func details(of take: Take, used: Bool) -> String {
        let seconds = String(format: "%.1f s", take.quality.seconds)
        if model.standalone { return seconds }
        return "\(seconds) · \(take.quality.score) of 100" + (used ? " · in reference" : "")
    }
    #endif

    /// A take's words. Tap them to correct them.
    @ViewBuilder fileprivate func words(of take: Take) -> some View {
        if model.editing?.take == take.id {
            HStack {
                TextField(
                    "What this take says",
                    text: Binding(get: { model.editing?.words ?? "" }, set: { model.editing?.words = $0 }),
                    axis: .vertical
                )
                .textFieldStyle(.roundedBorder)
                .onSubmit { Task { await model.saveWords() } }
                Button("Save") { Task { await model.saveWords() } }.linkStyle()
                Button("Cancel") { model.editing = nil }.linkStyle()
            }
        } else {
            Text(take.transcript.isEmpty ? "No words written down" : take.transcript)
                .foregroundStyle(take.transcript.isEmpty ? Theme.muted : Theme.ink)
                #if os(macOS)
                .lineLimit(1)
                .help("Click to correct the words")
                #else
                .lineLimit(2)
                #endif
                .onTapGesture { model.editing = (take.id, take.transcript) }
                .accessibilityAction(named: "Correct the words") { model.editing = (take.id, take.transcript) }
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
