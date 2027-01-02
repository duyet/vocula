import SwiftUI
import UniformTypeIdentifiers

extension AppModel {
    /// The chosen voice when it is the person's own, which only a Mac can speak. Never the one built into a device.
    var ownVoice: Voice? { standalone ? nil : voice }

    /// A ready sentence, played from the clip already made if there is one, and said otherwise.
    /// What is typed in the box stays.
    func hear(_ sentence: VoicePage.Sentence) {
        guard mayHear else { return }  // A comparison is heard by itself, and a recording is not played over.
        if let kept = sentence.kept, let turn = turns.first(where: { $0.id == kept }) {
            play(turn)
            return
        }
        let draft = text
        say(sentence.text)
        text = draft
    }

    /// The made clips as the rules see them.
    fileprivate var madeClips: [VoicePage.Made] {
        turns.map {
            VoicePage.Made(
                id: $0.id, voice: $0.voiceID, text: $0.text,
                plain: VoicePage.plain(
                    finished: $0.finished, sound: !$0.peaks.isEmpty, failed: $0.error != nil, effect: $0.effect != .normal,
                    stopped: $0.stopped),
                made: $0.made, model: $0.model, takes: $0.takes)
        }
    }
}

/// Under the box of one's own voice: hear it with one tap, and make it better.
struct VoiceCard: View {
    @Bindable var model: AppModel
    let voice: Voice

    private var sentences: [VoicePage.Sentence] {
        guard voice.ready else { return [] }
        return VoicePage.sentences(
            model.suggestions, voice: voice.id, model: model.catalogue?.speaker(for: voice)?.id,
            recorded: voice.takes.compactMap(\.created).max(), takes: voice.takes.map(\.id), made: model.madeClips)
    }

    private var recordings: [Take] {
        let ids = VoicePage.recordings(voice.takes.map { VoicePage.Recording(id: $0.id, problem: $0.quality.issue != nil) })
        return ids.compactMap { id in voice.takes.first { $0.id == id } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if !sentences.isEmpty || !recordings.isEmpty { hear }
            improve
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("voice-card")
        .fileImporter(isPresented: $model.pickingMore, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            model.addAudio()  // Where what came of the files is shown.
            Task { await model.addFiles(urls) }
        }
    }

    // MARK: Hear it

    private var hear: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("Hear \(voice.name)")
            ForEach(sentences, id: \.text) { sentence in
                row(sentence.text, caption: caption(sentence)) { model.hear(sentence) }
                    .disabled(!model.mayHear || model.generating && sentence.kept == nil)
            }
            ForEach(recordings) { take in
                row(
                    take.transcript.isEmpty ? "Your recording" : take.transcript,
                    caption: String(format: "Your recording · %.0f s", take.quality.seconds)
                ) { model.playTake(take.path) }
                .disabled(!model.mayHear)
            }
        }
    }

    private func caption(_ sentence: VoicePage.Sentence) -> String {
        if sentence.kept != nil { return "Made already" }
        #if os(iOS)
        if model.unlock.limited { return "Said by your voice · a free clip" }
        #endif
        return "Said by your voice"
    }

    private func row(_ words: String, caption: String, play: @escaping () -> Void) -> some View {
        Button(action: play) {
            HStack(spacing: 12) {
                Image(systemName: "play.circle.fill").font(.title3).symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Theme.accentText)
                VStack(alignment: .leading, spacing: 1) {
                    Text(words).font(.callout).lineLimit(2).multilineTextAlignment(.leading)
                    Text(caption).font(.caption).foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line))
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(Press())
        .accessibilityHint("Plays it")
    }

    // MARK: Improve it

    private var improve: some View {
        let amount = Amount(voice), step = voice.nextStep(in: model.heardIn)
        return VStack(alignment: .leading, spacing: 10) {
            heading("Improve this voice")
            VStack(alignment: .leading, spacing: 2) {
                Text(step.title(voice)).font(.headline)
                Text(step.reason ?? "\(Int(amount.seconds)) s of speech that can be used")
                    .font(.subheadline).foregroundStyle(Theme.muted)
            }
            .accessibilityElement(children: .combine)
            Button(action: read) {
                Label("Read a text aloud", systemImage: "mic.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(Pill(prominent: true))
            .disabled(model.uploading != nil)
            HStack(spacing: 20) {
                Button("Add audio files") { model.pickingMore = true }.linkStyle().disabled(model.uploading != nil)
                Button("All recordings", action: model.addAudio).linkStyle()
            }
            .frame(maxWidth: .infinity)
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.line))
    }

    /// The same flowing text as on the page of recordings, started from here.
    private func read() {
        model.addAudio()
        model.startRecording()
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.muted).padding(.leading, 4)
    }
}
