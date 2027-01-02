import SwiftUI

/// A voice's recordings: how much there is, and one line at a time to read for more.
/// A new voice starts here too, without a form.
struct RecordScreen: View {
    @Bindable var model: AppModel
    let voice: Voice
    private let device = UIDevice.current.model

    private var reading: Bool { !model.creating && model.recorderOpen }

    var body: some View {
        VStack(spacing: 14) {
            if reading {
                reader.transition(.opacity.combined(with: .offset(y: -20)))
            } else if model.creating {
                VStack(spacing: 4) {
                    Text("Make your voice").font(Theme.display(28)).tracking(-0.5)
                    if model.standalone {  // Said before anyone records: the device cannot speak in this voice.
                        Text("Record it here. Speaking in it needs a Mac.").font(.subheadline).foregroundStyle(Theme.muted)
                    }
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
                .transition(.opacity)
            }
            // One meter throughout: it moves over and carries on, as the same voice does.
            if !(reading && model.pending != nil), model.editing == nil {
                Meter(model: model, voice: voice, pending: model.recording ? model.recorded : 0, width: reading ? 200 : 250)
            }
            if !reading {
                if model.editing == nil { add }
                if model.creating { start.transition(.opacity) } else { recordings.transition(.opacity) }
            } else if model.pending == nil {
                VStack(spacing: 10) {
                    LiveWave(model: model)
                    Text(hint).font(.callout).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                    controls
                }
                .padding(.horizontal, 20)
                .transition(.opacity.combined(with: .offset(y: 20)))
            }
        }
        .frame(maxWidth: 620, maxHeight: .infinity, alignment: .top)
        .padding(.top, 12)
        .frame(maxWidth: .infinity)
        .animation(Theme.move, value: reading)
        .animation(Theme.move, value: model.creating)
        .animation(Theme.move, value: model.editing == nil)
        .fileImporter(isPresented: $model.pickingFiles, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { model.confirmed { Task { await model.addFiles(urls) } } }
        }
        .onDisappear {
            model.stopRecording()
            model.recorderFor = nil
        }
    }

    // MARK: What there is

    private var add: some View {
        HStack(spacing: 10) {
            Button { model.pickingFiles = true } label: {
                Label("Upload files", systemImage: "folder").frame(maxWidth: .infinity)
            }
            .buttonStyle(Pill(wide: false))
            Button { model.confirmed { model.startRecording() } } label: {
                Label("Record audio", systemImage: "mic.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(Pill(prominent: true, wide: false))
        }
        .disabled(model.uploading != nil || model.creating && !model.consent)
        .padding(.horizontal, 20)
    }

    /// Whose voice it is, asked before anything is recorded.
    private var start: some View {
        ScrollView {
            VStack(spacing: 14) {
                Button { model.consent.toggle() } label: {
                    HStack(spacing: 10) {
                        Image(systemName: model.consent ? "checkmark.circle.fill" : "circle")
                            .font(.title3).foregroundStyle(model.consent ? Theme.accent : Theme.muted)
                            .contentTransition(.symbolEffect(.replace))
                        Text("This is my voice, or the speaker agreed.").multilineTextAlignment(.leading)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(Press())
                .accessibilityAddTraits(model.consent ? .isSelected : [])
                HStack {
                    Text("Name").foregroundStyle(Theme.muted)
                    TextField("My voice", text: $model.newName).multilineTextAlignment(.trailing)
                }
                .padding(.horizontal, 16).frame(minHeight: 48)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
                about
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 4)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    @ViewBuilder private var about: some View {
        if model.standalone {
            VStack(spacing: 0) {
                Text("Recordings stay on this \(device)." + (model.creating
                    ? " You can move them to your Mac later."
                    : " Speaking in your own voice needs a Mac, and you can move them to one later."))
                    .font(.footnote).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                Button("Use a Mac") { model.showMac() }.linkStyle().font(.footnote)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var recordings: some View {
        List {
            Section { news }
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 2, leading: 4, bottom: 2, trailing: 4))
            if !voice.takes.isEmpty {
                Section {
                    ForEach(voice.takes.reversed()) { take in
                        row(take).swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) { Task { await model.delete(take) } }
                        }
                    }
                }
                .listRowBackground(Theme.surface)
                .listRowInsets(EdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 2))
            }
            Section { about }
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
        }
        .listSectionSpacing(.compact)
        .contentMargins(.top, 0, for: .scrollContent)
        .scrollContentBackground(.hidden)
    }

    /// What came of the last upload or recording.
    @ViewBuilder private var news: some View {
        if let status = model.uploading {
            HStack(spacing: 10) { ProgressView(); Text(status) }.font(.callout).foregroundStyle(Theme.muted)
        } else if let note = model.uploadNote, note.voice == voice.id {
            VStack(alignment: .leading, spacing: 0) {
                Text(note.text).font(.callout)
                if !note.takes.isEmpty {
                    Button("Remove these recordings") { Task { await model.removeUploaded() } }.linkStyle().font(.callout)
                }
            }
        } else if let note = model.note {
            Text(note).font(.callout).foregroundStyle(Theme.muted)
        }
        if !model.standalone, voice.ready {
            Button("Hear a test sentence", systemImage: "play.fill") { model.hearTest() }
                .linkStyle().font(.callout).disabled(model.generating)
                .frame(maxWidth: .infinity)
        }
    }

    private func row(_ take: Take) -> some View {
        HStack(spacing: 4) {
            IconButton(symbol: "play.fill", label: "Play recording") { model.playTake(take.path) }
            VStack(alignment: .leading, spacing: 2) {
                words(of: take)
                Text(details(of: take)).font(.footnote).foregroundStyle(Theme.muted)
                if let issue = take.quality.issue { Text(issue).font(.footnote).foregroundStyle(Theme.record) }
            }
            .padding(.vertical, 10)
            Spacer(minLength: 0)
            Menu {
                Button("Correct the words", systemImage: "pencil") { model.editing = (take.id, take.transcript) }
                Button("Record again", systemImage: "arrow.counterclockwise") { model.redo(take) }
                Button("Delete", systemImage: "trash", role: .destructive) { Task { await model.delete(take) } }
            } label: {
                Image(systemName: "ellipsis").foregroundStyle(Theme.muted)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Recording options")
        }
    }

    private func details(of take: Take) -> String {
        var parts = [String(format: "%.1f s", take.quality.seconds)]
        parts.insert(take.source ?? (Lines.all[take.language]?.contains(take.transcript) == true ? "Read aloud" : "Your own words"), at: 0)
        if !model.standalone {
            parts.append("\(take.quality.score) of 100")
            if voice.reference[take.language]?.contains(take.id) == true { parts.append("in use") }
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private func words(of take: Take) -> some View {
        if model.editing?.take == take.id {
            TextField(
                "What this recording says",
                text: Binding(get: { model.editing?.words ?? "" }, set: { model.editing?.words = $0 }), axis: .vertical)
            HStack(spacing: 20) {
                Button("Save") { Task { await model.saveWords() } }.linkStyle()
                Button("Cancel") { model.editing = nil }.linkStyle()
            }
        } else {
            Text(take.transcript.isEmpty ? "No words written down" : take.transcript)
                .foregroundStyle(take.transcript.isEmpty ? Theme.muted : Theme.ink).lineLimit(2)
                .onTapGesture { model.editing = (take.id, take.transcript) }
                .accessibilityAction(named: "Correct the words") { model.editing = (take.id, take.transcript) }
        }
    }

    // MARK: Reading a line

    @ViewBuilder private var reader: some View {
        VStack(spacing: 14) {
            HStack {
                if !model.lines.isEmpty, model.pending == nil {
                    Text("Line \(model.lineIndex + 1) of \(model.lines.count)").monospacedDigit().foregroundStyle(Theme.muted)
                    Button("Skip") { model.skipLine() }.linkStyle().disabled(model.recording)
                }
                Spacer()
                LanguageMenu(languages: model.languages, selected: model.language, offersAuto: model.offersAuto) {
                    model.choose(language: $0)
                }
                .disabled(model.recording || model.transcribing || model.pending != nil)
            }
            .font(.subheadline)
            SpeechModelNotice(model: model)
            GeometryReader { space in
                ScrollView {  // A line in a large text size is taller than its place.
                    if model.pending != nil {
                        review
                    } else {
                        Group {
                            if model.lines.isEmpty { freeSpeech } else { line }
                        }
                        .frame(maxWidth: .infinity, minHeight: space.size.height)
                        .id(model.lineIndex)
                        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 24)), removal: .opacity))
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .animation(Theme.move, value: model.lineIndex)
        }
        .padding(.horizontal, 20)
    }

    /// The line, with words lighting up as they are heard.
    private var line: some View {
        let heard = model.wordsHeard
        return model.line.split(separator: " ").enumerated()
            .reduce(Text("")) { text, word in
                let color = !model.recording || !model.liveWords ? Theme.ink
                    : word.offset < heard ? Theme.ink : word.offset == heard ? Theme.accentText : Theme.muted
                return text + Text((word.offset == 0 ? "" : " ") + word.element).foregroundColor(color)
            }
            .font(Theme.display(28))
            .tracking(-0.5)
            .lineSpacing(4)
            .multilineTextAlignment(.center)
            .animation(.easeInOut(duration: 0.18), value: heard)
    }

    /// No set line: the words appear as they are said.
    private var freeSpeech: some View {
        VStack(spacing: 12) {
            Text("Say anything for a few seconds").font(Theme.display(28)).multilineTextAlignment(.center)
            Text(model.heard.isEmpty ? " " : model.heard).multilineTextAlignment(.center)
                .animation(.easeInOut(duration: 0.18), value: model.heard)
            if model.recording {
                Text((model.heardLanguage.map { Language.name($0) + " · " } ?? "") + "\(model.secondsLeft ?? 0) s left")
                    .font(.footnote).monospacedDigit().foregroundStyle(Theme.muted)
            }
        }
    }

    private var hint: String {
        if model.transcribing { return model.liveStatus ?? "Writing down what you said…" }
        if model.recording { return model.liveStatus ?? "Read it at your own pace, then tap Done." }
        return model.note ?? "Only your own voice, or someone who agreed."
    }

    private var controls: some View {
        HStack(spacing: 10) {
            if model.recording {
                Button { model.stopRecording() } label: { Text("Done").frame(maxWidth: .infinity) }
                    .buttonStyle(Pill(prominent: true))
            } else {
                Button("Close") { model.recorderFor = nil }.buttonStyle(Pill())
                Button(model.lines.isEmpty ? "Record" : "Read this line", systemImage: "mic.fill") { model.startRecording() }
                    .buttonStyle(Pill(prominent: true))
            }
        }
        .disabled(model.transcribing)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .animation(Theme.move, value: model.recording)
    }

    /// A free take is saved only once its words are right, because the voice model learns from them.
    @ViewBuilder private var review: some View {
        if let pending = model.pending {
            VStack(alignment: .leading, spacing: 16) {
                Text("Check the words before saving").font(Theme.display(22))
                TextField(
                    "Type what you said",
                    text: Binding(get: { model.pending?.text ?? "" }, set: { model.pending?.text = $0 }), axis: .vertical)
                    .lineLimit(2...6)
                    .padding(14)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
                    .disabled(model.transcribing)
                LanguageMenu(languages: model.languages, selected: pending.language) { code in
                    Task { await model.relisten(in: code) }
                }
                .disabled(model.transcribing)  // One request at a time, so no older answer lands last.
                if let note = model.note { Text(note).font(.callout).foregroundStyle(Theme.muted) }
                HStack(spacing: 10) {
                    Button("Discard") { model.pending = nil }.buttonStyle(Pill())
                    Button("Save") { model.savePending() }.buttonStyle(Pill(prominent: true))
                        .disabled(pending.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.transcribing)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

/// A half circle that fills with speech around the voice, which gains its colours on the way.
private struct Meter: View {
    let model: AppModel
    let voice: Voice
    /// Seconds of the take being recorded, drawn pale until it has passed the checks.
    let pending: Double
    let width: CGFloat

    private var minimum: Double { voice.minSeconds ?? 5 }
    private var best: Double { voice.bestSeconds ?? 12 }
    private var seconds: Double { voice.cleanSeconds }

    private var caption: String {
        if model.standalone { return "recorded" }
        return seconds >= best ? "clean speech, best" : seconds >= minimum ? "clean speech, good" : "clean speech"
    }

    var body: some View {
        VStack(spacing: 2) {
            ZStack(alignment: .top) {
                gauge.frame(width: width, height: width / 2 + 6).padding(.top, 20)
                VoiceOrb(
                    palette: model.palette(of: voice), form: min(1, (seconds + pending) / best), active: model.recording,
                    level: { model.recording ? Double(model.levels.last ?? 0) : model.player.level(at: $0) })
                    .frame(width: width * 0.7)
                    .padding(.top, 20 + width * 0.15)
                marks
            }
            .frame(width: width)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(Int(seconds + pending)) s").font(Theme.display(26)).monospacedDigit()
                    .contentTransition(.numericText())
                Text(caption).font(.subheadline).foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Int(seconds)) seconds \(caption). Good from \(Int(minimum)) seconds, best from \(Int(best)).")
    }

    private var gauge: some View {
        let style = StrokeStyle(lineWidth: 10, lineCap: .round)
        let filled = min(1, seconds / best), coming = min(1, (seconds + pending) / best)
        return ZStack {
            Arc(fraction: 1, inset: 6).stroke(Theme.bubble, style: style)
            if pending > 0 { Arc(fraction: coming, inset: 6).stroke(Theme.accent.opacity(0.45), style: style) }
            if filled > 0 { Arc(fraction: filled, inset: 6).stroke(Theme.accent, style: style) }
            Tick(fraction: minimum / best, inset: 10).stroke(Theme.ink, lineWidth: 2)
        }
        .animation(Theme.fill, value: filled)
        .animation(.linear(duration: 0.1), value: coming)
    }

    private var marks: some View {
        ZStack {
            Text("good from \(Int(minimum)) s").frame(maxWidth: .infinity, alignment: .leading)
                .offset(x: -width * 0.02)
            Text("best \(Int(best)) s").frame(maxWidth: .infinity, alignment: .trailing)
                .offset(x: width * 0.06, y: width / 2 + 34)
            Text("0 s").frame(maxWidth: .infinity, alignment: .leading).offset(y: width / 2 + 34)
        }
        .font(.caption).foregroundStyle(Theme.muted)
    }
}
