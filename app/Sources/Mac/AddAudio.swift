import SwiftUI
import UniformTypeIdentifiers

/// A voice's recordings: how much there is, where more is added, and one line at a time to read.
/// A new voice starts here too, without a form.
struct AddAudioView: View {
    @Bindable var model: AppModel
    let voice: Voice

    private var reading: Bool { !model.creating && model.recorderOpen }

    var body: some View {
        VStack(spacing: 0) {
            if reading {
                recorder.transition(.opacity)
            } else {
                page.transition(.opacity)
            }
        }
        .animation(Theme.move, value: reading)
        .animation(Theme.move, value: model.creating)
        .fileImporter(isPresented: $model.pickingFiles, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { model.confirmed { Task { await model.addFiles(urls) } } }
        }
        .onDisappear {
            model.stopRecording()
            model.recorderFor = nil
        }
    }

    /// A bar along the bottom of the page.
    private func foot(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.line).frame(height: 1)
            HStack(spacing: 12) { content() }
                .padding(.horizontal, 20).padding(.vertical, 8)
                .frame(minHeight: 60)
        }
    }

    // MARK: What there is

    private var page: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 20) {
                    HStack(spacing: 24) {
                        VoiceMeter(model: model, voice: voice, pending: 0, width: 210).frame(width: 240)
                        DropArea(model: model)
                    }
                    if model.creating { start } else if !voice.takes.isEmpty { recordings }
                }
                .padding(.horizontal, 24).padding(.bottom, 20)
            }
            .scrollBounceBehavior(.basedOnSize)
            news
        }
    }

    /// Whose voice it is, asked before anything is recorded.
    private var start: some View {
        HStack(spacing: 24) {
            Button { model.consent.toggle() } label: {
                HStack(spacing: 9) {
                    Image(systemName: model.consent ? "checkmark.circle.fill" : "circle")
                        .font(.title3).foregroundStyle(model.consent ? Theme.accent : Theme.muted)
                        .contentTransition(.symbolEffect(.replace))
                    Text("This is my voice, or the speaker agreed.")
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(Press())
            .accessibilityAddTraits(model.consent ? .isSelected : [])
            Spacer()
            HStack(spacing: 10) {
                Text("Name").foregroundStyle(Theme.muted)
                TextField("My voice", text: $model.newName).textFieldStyle(.plain)
                    .padding(.horizontal, 11).frame(width: 180, height: 30)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.line))
            }
        }
    }

    /// What came of the last upload or recording.
    @ViewBuilder private var news: some View {
        if let status = model.uploading {
            foot {
                ProgressView().controlSize(.small)
                Text(status).lineLimit(1)
                Spacer()
            }
        } else if let note = model.uploadNote, note.voice == voice.id {
            foot {
                Image(systemName: note.takes.isEmpty ? "info.circle" : "checkmark").foregroundStyle(Theme.accentText)
                Text(note.text).textSelection(.enabled)
                Spacer()
                if !note.takes.isEmpty {
                    Button("Undo") { Task { await model.removeUploaded() } }.buttonStyle(Pill())
                }
            }
        } else if let note = model.note {
            foot {
                Text(note).foregroundStyle(Theme.muted)
                Spacer()
            }
        }
    }

    private var recordings: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(voice.takes.count == 1 ? "1 recording" : "\(voice.takes.count) recordings").fontWeight(.semibold)
                Button("Hear a test sentence") { model.hearTest() }.linkStyle().disabled(!voice.ready || model.generating)
                Spacer()
                column("Length", 54)
                column("Quality of 100", 92)
                column("Use", 54)
                Color.clear.frame(width: 26, height: 1)
            }
            .font(.callout)
            .padding(.horizontal, 8).padding(.bottom, 8)
            Rectangle().fill(Theme.line).frame(height: 1)
            LazyVStack(spacing: 2) {
                ForEach(voice.takes.reversed()) { take in row(take) }
            }
            .padding(.top, 4)
        }
    }

    private func column(_ text: String, _ width: CGFloat) -> some View {
        Text(text).foregroundStyle(Theme.muted).frame(width: width, alignment: .leading)
    }

    private func row(_ take: Take) -> some View {
        HStack(spacing: 12) {
            IconButton(symbol: "play.fill", label: "Play recording") { model.playTake(take.path) }
            VStack(alignment: .leading, spacing: 1) {
                words(of: take)
                if let issue = take.quality.issue {
                    Text(issue).font(.subheadline).foregroundStyle(Theme.record)
                } else {
                    Text(source(of: take)).font(.subheadline).foregroundStyle(Theme.muted).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Text(String(format: "%.1f s", take.quality.seconds)).monospacedDigit().frame(width: 54, alignment: .leading)
            Text("\(take.quality.score)").monospacedDigit().frame(width: 92, alignment: .leading)
            if voice.reference[take.language]?.contains(take.id) == true {
                Text("In use").foregroundStyle(Theme.accentText).frame(width: 54, alignment: .leading)
            } else {
                column("Kept", 54)
            }
            Menu { actions(take) } label: { Image(systemName: "ellipsis") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 26)
                .accessibilityLabel("Recording options")
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .contentShape(Rectangle())
        .contextMenu { actions(take) }
    }

    @ViewBuilder private func actions(_ take: Take) -> some View {
        Button("Correct the words") { model.editing = (take.id, take.transcript) }
        Button("Record again") { model.redo(take) }
        Button("Delete", role: .destructive) { Task { await model.delete(take) } }
    }

    private func source(of take: Take) -> String {
        (take.source ?? (Lines.all[take.language]?.contains(take.transcript) == true ? "Read aloud" : "Your own words"))
            + ", " + Language.name(take.language)
    }

    /// A recording's words. Click them to correct them: a wrong one is copied into the voice.
    @ViewBuilder private func words(of take: Take) -> some View {
        if model.editing?.take == take.id {
            HStack(spacing: 10) {
                TextField(
                    "What this recording says",
                    text: Binding(get: { model.editing?.words ?? "" }, set: { model.editing?.words = $0 }), axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await model.saveWords() } }
                Button("Save") { Task { await model.saveWords() } }.linkStyle()
                Button("Cancel") { model.editing = nil }.linkStyle()
            }
        } else {
            Text(take.transcript.isEmpty ? "No words written down" : take.transcript)
                .foregroundStyle(take.transcript.isEmpty ? Theme.muted : Theme.ink)
                .lineLimit(1)
                .help("Click to correct the words")
                .onTapGesture { model.editing = (take.id, take.transcript) }
                .accessibilityAction(named: "Correct the words") { model.editing = (take.id, take.transcript) }
        }
    }

    // MARK: Reading a line

    private var recorder: some View {
        VStack(spacing: 0) {
            VStack(spacing: 14) {
                if !model.lines.isEmpty, model.pending == nil {
                    HStack(spacing: 12) {
                        Text("Line \(model.lineIndex + 1) of \(model.lines.count)").monospacedDigit().foregroundStyle(Theme.muted)
                        Button("Skip") { model.skipLine() }.linkStyle().disabled(model.recording)
                        Spacer()
                    }
                }
                SpeechModelNotice(model: model)
                Spacer(minLength: 0)
                if model.pending?.voice == voice.id {
                    review
                } else {
                    Group {
                        if model.lines.isEmpty { freeSpeech } else { PracticeLine(model: model, size: 26) }
                    }
                    .frame(maxWidth: 680)
                    .id(model.lineIndex)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 24)), removal: .opacity))
                    Spacer(minLength: 0)
                    VoiceMeter(model: model, voice: voice, pending: model.recording ? model.recorded : 0, width: 190)
                    Text(hint).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(Theme.move, value: model.lineIndex)
            if model.pending?.voice != voice.id { foot { controls } }
        }
    }

    @ViewBuilder private var controls: some View {
        if model.recording {
            Image(systemName: "mic.fill").foregroundStyle(.white)
                .frame(width: 38, height: 38).background(Theme.record, in: Circle())
                .accessibilityHidden(true)
            LiveWave(model: model)
            Button("Done") { model.stopRecording() }.buttonStyle(Pill(prominent: true)).keyboardShortcut(.defaultAction)
        } else {
            Button("Close") { model.recorderFor = nil }.buttonStyle(Pill()).disabled(model.transcribing)
            Spacer()
            if voice.ready {
                Button("Hear a test sentence", systemImage: "play.fill") { model.hearTest() }
                    .buttonStyle(Pill()).disabled(model.generating || model.transcribing)
            }
            Button(model.lines.isEmpty ? "Record" : "Read this line", systemImage: "mic.fill") { model.startRecording() }
                .buttonStyle(Pill(prominent: true)).disabled(model.transcribing).keyboardShortcut(.defaultAction)
        }
    }

    /// No set line: the words appear as they are said.
    private var freeSpeech: some View {
        VStack(spacing: 12) {
            Text("Say anything for a few seconds").font(Theme.display(26)).multilineTextAlignment(.center)
            Text(model.heard.isEmpty ? " " : model.heard).font(.title3).multilineTextAlignment(.center)
                .animation(.easeInOut(duration: 0.18), value: model.heard)
            if model.recording {
                Text((model.heardLanguage.map { Language.name($0) + " · " } ?? "") + "\(model.secondsLeft ?? 0) s left")
                    .monospacedDigit().foregroundStyle(Theme.muted)
            }
        }
    }

    private var hint: String {
        if model.transcribing { return model.liveStatus ?? "Writing down what you said…" }
        if model.recording { return model.liveStatus ?? "Read it at your own pace, then press Done." }
        return model.note ?? "Only your own voice, or someone who agreed."
    }

    /// A free take is saved only once its words are right, because the voice model learns from them.
    @ViewBuilder private var review: some View {
        if let pending = model.pending {
            VStack(alignment: .leading, spacing: 14) {
                Text("Check the words before saving").font(Theme.display(22))
                TextField(
                    "Type what you said",
                    text: Binding(get: { model.pending?.text ?? "" }, set: { model.pending?.text = $0 }), axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .lineLimit(2...6)
                    .padding(14)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
                    .disabled(model.transcribing)
                if model.transcribing {
                    Text(model.liveStatus ?? "Writing down what you said…").foregroundStyle(Theme.muted)
                } else if let note = model.note {
                    Text(note).foregroundStyle(Theme.muted)
                }
                HStack(spacing: 10) {
                    LanguageMenu(languages: model.languages, selected: pending.language) { code in
                        Task { await model.relisten(in: code) }
                    }
                    .disabled(model.transcribing)  // One request at a time, so no older answer lands last.
                    Spacer()
                    Button("Discard") { model.pending = nil }.buttonStyle(Pill())
                    Button("Save") { model.savePending() }.buttonStyle(Pill(prominent: true))
                        .disabled(pending.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.transcribing)
                }
            }
            .frame(maxWidth: 560)
        }
    }
}

/// Where audio is added: drop files on it, choose them, or start recording.
private struct DropArea: View {
    @Bindable var model: AppModel

    /// Not before the person said whose voice it is.
    private var closed: Bool { model.uploading != nil || model.creating && !model.consent }

    var body: some View {
        VStack(spacing: 6) {
            Text(model.dropTargeted ? "Drop to add" : "Drop audio here").fontWeight(.semibold)
            Text("WAV, MP3, M4A and more. One speaker per file.").foregroundStyle(Theme.muted)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { buttons }
                VStack(spacing: 8) { buttons }
            }
            .disabled(closed)
            .padding(.top, 10)
        }
        .multilineTextAlignment(.center)
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 180)
        .background(Theme.accent.opacity(model.dropTargeted ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20).strokeBorder(
                model.dropTargeted ? Theme.accent : Theme.muted.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
        .dropDestination(for: URL.self) { urls, _ in
            guard !closed else {
                if model.creating { model.note = "First say whose voice it is, then drop the files again." }
                return false
            }
            model.confirmed { Task { await model.addFiles(urls) } }
            return !urls.isEmpty
        } isTargeted: {
            model.dropTargeted = $0
        }
    }

    @ViewBuilder private var buttons: some View {
        Button("Upload files", systemImage: "folder") { model.pickingFiles = true }.buttonStyle(Pill())
        Button("Record audio", systemImage: "mic.fill") { model.confirmed { model.startRecording() } }
            .buttonStyle(Pill(prominent: true))
    }
}
