import SwiftUI

/// One text to read aloud, or anything one likes where there is none. The text has most of the
/// screen, and what to do next stays right under it.
struct Reader: View {
    @Bindable var model: AppModel
    let voice: Voice

    var body: some View {
        VStack(spacing: 14) {
            top
            SpeechModelNotice(model: model)
            if model.pending?.voice == voice.id {
                Spacer(minLength: 0)
                review
                Spacer(minLength: 0)
            } else {
                Spacer(minLength: 0)
                Group {
                    if model.lines.isEmpty { freeSpeech } else { Passage(model: model) }
                }
                .id(model.lineIndex)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 24)), removal: .opacity))
                .layoutPriority(1)
                Spacer(minLength: 0)
                VStack(spacing: 10) {
                    ReadingMeter(model: model, voice: voice)
                    if model.recording { LiveWave(model: model).transition(.opacity) }
                    Text(hint).font(.callout).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                    controls
                }
            }
        }
        .frame(maxWidth: 640)
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(Theme.move, value: model.lineIndex)
        .animation(Theme.move, value: model.recording)
        #if os(iOS)
        .sensoryFeedback(.impact, trigger: model.recording)
        #endif
    }

    private var top: some View {
        HStack(spacing: 12) {
            if !model.lines.isEmpty, model.pending == nil {
                Text("Text \(model.lineIndex + 1) of \(model.lines.count)").monospacedDigit().foregroundStyle(Theme.muted)
                Button("Skip") { model.skipLine() }.linkStyle().disabled(model.recording)
            }
            Spacer()
            RecordingLanguage(model: model)
                .disabled(model.recording || model.transcribing || model.pending != nil)
        }
        .font(.subheadline)
    }

    /// No set text: the words appear as they are said.
    private var freeSpeech: some View {
        VStack(spacing: 12) {
            Text("Say anything for a few seconds").font(Theme.display(26)).multilineTextAlignment(.center)
            Text(model.heard.isEmpty ? " " : model.heard).font(.title3).multilineTextAlignment(.center)
                .animation(.easeInOut(duration: 0.18), value: model.heard)
            if model.recording {
                Text((model.heardLanguage.map { Language.name($0) + " · " } ?? "") + "\(model.secondsLeft ?? 0) s left")
                    .font(.footnote).monospacedDigit().foregroundStyle(Theme.muted)
            }
        }
    }

    private var hint: String {
        if model.transcribing { return model.liveStatus ?? "Writing down what you said…" }
        if model.recording {
            return model.liveStatus
                ?? (model.liveWords && !model.lines.isEmpty ? "Read at your own pace. It stops by itself at the end." : "Read at your own pace, then press Done.")
        }
        return model.note ?? "Only your own voice, or someone who agreed."
    }

    private var controls: some View {
        HStack(spacing: 10) {
            if model.recording {
                Button("Start over", systemImage: "arrow.counterclockwise") { model.restartRecording() }.buttonStyle(Pill())
                Button { model.stopRecording() } label: { Label("Done", systemImage: "checkmark") }
                    .buttonStyle(Pill(prominent: true)).keyboardShortcut(.defaultAction)
            } else {
                Button("Close") { model.recorderFor = nil }.buttonStyle(Pill())
                Button(model.lines.isEmpty ? "Record" : "Start reading", systemImage: "mic.fill") { model.startRecording() }
                    .buttonStyle(Pill(prominent: true)).keyboardShortcut(.defaultAction)
            }
        }
        .disabled(model.transcribing)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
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
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line))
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
                    Spacer(minLength: 0)
                    Button("Discard") { model.pending = nil }.buttonStyle(Pill(wide: false))
                    Button("Save") { model.savePending() }.buttonStyle(Pill(prominent: true, wide: false))
                        .disabled(pending.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.transcribing)
                }
            }
        }
    }
}

/// What is spoken in the recordings that are added next, read aloud or uploaded.
struct RecordingLanguage: View {
    let model: AppModel

    var body: some View {
        LanguageMenu(languages: model.languages, selected: model.language, first: model.offersAuto ? Language.auto : nil) {
            model.choose(language: $0)
        }
    }
}

/// A voice that does not exist yet: whose it is, its name, and one clear start.
struct NewVoice: View {
    @Bindable var model: AppModel

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                VoiceOrb(palette: model.palette(of: .new("")), form: model.consent ? 0.45 : 0).frame(width: 112, height: 112)
                VStack(spacing: 5) {
                    Text("Make your voice").font(Theme.display(28)).tracking(-0.5)
                    Text(model.standalone
                        ? "Read one text aloud, about 15 seconds. Speaking in your voice needs a Mac."  // Said before anyone records.
                        : "Read one text aloud, about 15 seconds.")
                        .font(.subheadline).foregroundStyle(Theme.muted)
                }
                .multilineTextAlignment(.center)
                form
                VStack(spacing: 4) {
                    Button { model.confirmed { model.startRecording() } } label: {
                        Label("Record audio", systemImage: "mic.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(Pill(prominent: true))
                    Button("Or upload a recording") { model.pickingFiles = true }.linkStyle()
                        .frame(minHeight: 32)
                }
                .disabled(!model.consent || model.uploading != nil)
                #if os(iOS)
                about
                #endif
            }
            .frame(maxWidth: 400)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.center)
        .animation(Theme.move, value: model.consent)
    }

    /// Whose voice it is is asked before anything is recorded.
    private var form: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Name").foregroundStyle(Theme.muted)
                TextField("My voice", text: $model.newName).textFieldStyle(.plain).multilineTextAlignment(.trailing)
            }
            .padding(.horizontal, 16).frame(minHeight: 48)
            Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 16)
            HStack {
                Text("Language").foregroundStyle(Theme.muted)
                Spacer()
                RecordingLanguage(model: model)
            }
            .padding(.leading, 16).padding(.trailing, 9).frame(minHeight: 48)
            Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 16)
            Button { model.consent.toggle() } label: {
                HStack(spacing: 11) {
                    Image(systemName: model.consent ? "checkmark.circle.fill" : "circle")
                        .font(.title2).foregroundStyle(model.consent ? Theme.accent : Theme.muted)
                        .contentTransition(.symbolEffect(.replace))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("This is my voice, or the speaker agreed")
                        if !model.consent {
                            Text("Tick this to continue").font(.footnote).foregroundStyle(Theme.accentText)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(Press())
            .accessibilityLabel("This is my voice, or the speaker agreed")
            .accessibilityAddTraits(model.consent ? .isSelected : [])
            #if os(iOS)
            .sensoryFeedback(.selection, trigger: model.consent)
            #endif
        }
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.line))
    }

    #if os(iOS)
    @ViewBuilder private var about: some View {
        if model.standalone {
            VStack(spacing: 0) {
                Text("Recordings stay on this \(device). You can move them to your Mac later.")
                    .font(.footnote).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                Button("Use a Mac") { model.showMac() }.linkStyle().font(.footnote)
            }
        }
    }
    #endif
}
