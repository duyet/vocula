import SwiftUI

/// A voice's recordings: how much there is, and the page where one more is read.
/// A new voice starts here too.
struct RecordScreen: View {
    @Bindable var model: AppModel
    let voice: Voice

    @Environment(\.dynamicTypeSize) private var size

    private var reading: Bool { !model.creating && model.recorderOpen }
    private var step: NextStep { voice.nextStep(in: model.heardIn) }

    var body: some View {
        Group {
            if reading {
                Reader(model: model, voice: voice).transition(.opacity.combined(with: .offset(y: 20)))
            } else if model.creating {
                NewVoice(model: model).transition(.opacity)
            } else {
                page.transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(Theme.move, value: reading)
        .animation(Theme.move, value: model.creating)
        .animation(Theme.move, value: model.editing == nil)
        .fileImporter(isPresented: $model.pickingFiles, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { model.confirmed { Task { await model.addFiles(urls) } } }
        }
        .onDisappear {
            model.stopRecording()
            model.recorderFor = nil
            model.note = nil
        }
    }

    // MARK: What there is

    /// Side by side on an iPad, which has the width for it.
    @ViewBuilder private var page: some View {
        if model.wide {
            HStack(alignment: .top, spacing: 8) {
                VStack(spacing: 18) { summary; about }
                    .padding(20)
                    .frame(width: 290)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 24))
                    .padding(.top, 8)
                recordings
            }
            .frame(maxWidth: 900)
            .padding(.leading, 20)
        } else {
            VStack(spacing: 10) {
                if model.editing == nil { summary.padding(.horizontal, 20) }  // The keyboard takes half the screen.
                recordings
            }
        }
    }

    private var summary: some View {
        VStack(spacing: 14) {
            VoiceMeter(model: model, voice: voice, width: 190)
            VStack(spacing: 2) {
                NextButton(model: model, voice: voice)
                // The blue button says something else, so recording is offered under it.
                if !step.records, !model.standalone { Button("Record audio") { model.startRecording() }.linkStyle() }
                Button("Or upload a recording") { model.pickingFiles = true }.linkStyle()
            }
            .disabled(model.uploading != nil)
        }
    }

    @ViewBuilder private var about: some View {
        if model.standalone {
            VStack(spacing: 0) {
                Text("Your own voice speaks only with a Mac. Recordings stay on this \(device), and you can move them to one later.")
                    .font(.footnote).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                Button("Use a Mac") { model.showMac() }.linkStyle().font(.footnote)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("needs-mac")
        }
    }

    private var recordings: some View {
        List {
            // Said first, as without a Mac this voice cannot speak.
            if !model.wide, model.standalone {
                Section { about }
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            Section { news }
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 2, leading: 4, bottom: 2, trailing: 4))
            if !voice.heard(in: model.heardIn).isEmpty {
                Section { HeardStrip(model: model, voice: voice).padding(.vertical, 4) }
                    .listRowBackground(Theme.surface)
            }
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
                if !model.standalone {
                    Section { ListenYourself() }
                        .listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
            }
        }
        .listSectionSpacing(.compact)
        .contentMargins(.top, 0, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .animation(Theme.move, value: model.inspecting)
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
        if !model.standalone, voice.ready, step != .hear {
            Button("Hear a test sentence", systemImage: "play.fill") { model.hearTest() }
                .linkStyle().font(.callout).disabled(model.generating)
                .frame(maxWidth: .infinity)
        }
    }

    private func row(_ take: Take) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            line(take)
            if model.inspecting == take.id {
                Measures(quality: take.quality).padding(.leading, 44).padding([.trailing, .bottom], 14).transition(.opacity)
            }
        }
    }

    private func line(_ take: Take) -> some View {
        HStack(spacing: 4) {
            IconButton(symbol: "play.fill", label: "Play recording") { model.playTake(take.path) }
            VStack(alignment: .leading, spacing: 2) {
                words(of: take)
                Text(details(of: take)).font(.footnote).foregroundStyle(Theme.muted)
                if let issue = take.quality.issue { Text(issue).font(.footnote).foregroundStyle(Theme.record) }
                if size.isAccessibilitySize { SoundWord(model: model, take: take) }
            }
            .padding(.vertical, 10)
            Spacer(minLength: 0)
            if !size.isAccessibilitySize { SoundWord(model: model, take: take).font(.footnote).fixedSize() }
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
        parts.insert(take.source ?? (Lines.has(take.transcript, in: take.language) ? "Read aloud" : "Your own words"), at: 0)
        if !model.standalone, take.quality.issue == nil {
            parts.append(voice.uses(take, in: model.heardIn) ? "in use" : "spare")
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
}
