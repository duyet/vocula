import SwiftUI

/// A voice's recordings: how much there is, and one line at a time to read for more.
struct RecordScreen: View {
    @Bindable var model: AppModel
    let voice: Voice
    @Namespace private var space
    private let device = UIDevice.current.model

    private var reading: Bool { model.recorderOpen }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if reading { reader } else { overview }
            }
            .frame(maxWidth: 620)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .animation(Theme.move, value: reading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) { if reading, model.pending == nil { controls } }
        .fileImporter(isPresented: $model.pickingFiles, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { Task { await model.addFiles(urls) } }
        }
        .onDisappear {
            model.stopRecording()
            model.recorderFor = nil
        }
    }

    private func meter(_ width: CGFloat) -> some View {
        Meter(
            model: model, voice: voice, pending: model.recording ? model.recorded : 0, width: width)
            .matchedGeometryEffect(id: "meter", in: space)
    }

    // MARK: What there is

    @ViewBuilder private var overview: some View {
        meter(250)
        HStack(spacing: 10) {
            Button("Add files", systemImage: "folder") { model.pickingFiles = true }.buttonStyle(Pill())
            Button("Record", systemImage: "mic.fill") { model.startRecording() }.buttonStyle(Pill(prominent: true))
                .accessibilityLabel("Record audio")
        }
        .disabled(model.uploading != nil)
        if let status = model.uploading {
            HStack(spacing: 10) { ProgressView(); Text(status) }.font(.callout).foregroundStyle(Theme.muted)
        } else if let note = model.uploadNote, note.voice == voice.id {
            VStack(alignment: .leading, spacing: 0) {
                Text(note.text).font(.callout)
                if !note.takes.isEmpty {
                    Button("Remove these recordings") { Task { await model.removeUploaded() } }.linkStyle().font(.callout)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if let note = model.note {
            Text(note).font(.callout).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
        }
        if model.standalone {
            VStack(spacing: 0) {
                Text("These stay on this \(device). Speaking in your own voice needs a Mac, and you can move them to one later.")
                    .font(.footnote).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                Button("About your own voice") { model.showMac() }.linkStyle().font(.footnote)
            }
        } else if voice.ready {
            Button("Hear a test sentence", systemImage: "play.fill") { model.hearTest() }
                .linkStyle().font(.callout).disabled(model.generating)
        }
        if !voice.takes.isEmpty {
            VStack(spacing: 0) {
                ForEach(voice.takes.reversed()) { take in
                    row(take)
                    if take.id != voice.takes.first?.id { Divider().padding(.leading, 56) }
                }
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22))
        }
    }

    private func row(_ take: Take) -> some View {
        HStack(spacing: 4) {
            IconButton(symbol: "play.fill", label: "Play recording") { model.playTake(take.path) }.padding(.leading, 8)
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
        if let source = take.source { parts.insert(source, at: 0) }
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
        if model.pending != nil {
            review
        } else {
            Group {
                if model.lines.isEmpty { freeSpeech } else { line }
            }
            .frame(maxWidth: .infinity, minHeight: 128)
            .id(model.lineIndex)
            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 24)), removal: .opacity))
            LiveWave(model: model)
            meter(200)
            Text(hint).font(.callout).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
        }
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
                Button("Done", systemImage: "checkmark") { model.stopRecording() }.buttonStyle(Pill(prominent: true))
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
                    palette: model.palette(of: voice), form: min(1, 0.15 + (seconds + pending) / best), active: model.recording,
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
