import SwiftUI
import UniformTypeIdentifiers

/// A voice's recordings: how much there is, where more is added, and one line at a time to read.
/// A new voice starts here too, without a form.
struct AddAudioView: View {
    @Bindable var model: AppModel
    let voice: Voice

    private var reading: Bool { !model.creating && model.recorderOpen }

    var body: some View {
        Group {
            if reading {
                Reader(model: model, voice: voice).transition(.opacity)
            } else if model.creating {
                VStack(spacing: 0) {
                    NewVoice(model: model).dropsAudio(model)
                    news
                }
                .transition(.opacity)
            } else {
                page.transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                .frame(minHeight: 52)
        }
    }

    // MARK: What there is

    private var page: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 20) {
                    HStack(spacing: 24) {
                        VoiceMeter(model: model, voice: voice, width: 160)
                        DropArea(model: model)
                    }
                    if !voice.takes.isEmpty { recordings }
                }
                .frame(maxWidth: 760)
                .padding(.horizontal, 24).padding(.vertical, 12)
                .frame(maxWidth: .infinity)
            }
            news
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
        (take.source ?? (Lines.has(take.transcript, in: take.language) ? "Read aloud" : "Your own words"))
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
}

private extension View {
    /// Files dropped here are added to the voice.
    func dropsAudio(_ model: AppModel) -> some View {
        dropDestination(for: URL.self) { urls, _ in
            // Not before the person said whose voice it is.
            guard model.uploading == nil, !model.creating || model.consent else {
                if model.creating { model.note = "First say whose voice it is, then drop the files again." }
                return false
            }
            model.confirmed { Task { await model.addFiles(urls) } }
            return !urls.isEmpty
        } isTargeted: {
            model.dropTargeted = $0
        }
    }
}

/// Where audio is added: record it, drop files, or choose them.
private struct DropArea: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 8) {
            Button("Record audio", systemImage: "mic.fill") { model.startRecording() }
                .buttonStyle(Pill(prominent: true))
            HStack(spacing: 6) {
                Button("Or upload a recording") { model.pickingFiles = true }.linkStyle()
                RecordingLanguage(model: model)
            }
            Text(model.dropTargeted ? "Drop to add" : "You can also drop files here: WAV, MP3, M4A and more, one speaker each.")
                .font(.callout).foregroundStyle(Theme.muted)
        }
        .disabled(model.uploading != nil)
        .multilineTextAlignment(.center)
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 132)
        .background(Theme.accent.opacity(model.dropTargeted ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20).strokeBorder(
                model.dropTargeted ? Theme.accent : Theme.muted.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
        .dropsAudio(model)
        .animation(Theme.move, value: model.dropTargeted)
    }
}
