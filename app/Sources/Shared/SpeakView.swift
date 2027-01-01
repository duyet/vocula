import SwiftUI

struct SpeakView: View {
    @Bindable var model: AppModel
    let voice: Voice

    var body: some View {
        VStack(spacing: 0) {
            if model.thread.isEmpty {
                Spacer()
                Text(voice.ready ? "What should \(voice.name) say?" : "Record one clean line in Teach first.")
                    .font(Theme.serif(30))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 30)
                Spacer()
            } else {
                thread
            }
            composer.frame(maxWidth: 680).padding(.horizontal, 24).padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity)
    }

    private var thread: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(spacing: 22) {
                    ForEach(model.thread) { turn in
                        TurnView(model: model, turn: turn).id(turn.id)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .frame(maxWidth: 680)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            #if os(iOS)
            .scrollDismissesKeyboard(.interactively)
            #endif
            .onAppear { scroll.scrollTo("end") }
            .onChange(of: model.thread.count) { withAnimation { scroll.scrollTo("end") } }
            .onChange(of: model.thread.last?.sentences.count) { withAnimation { scroll.scrollTo("end") } }
        }
    }

    /// The demo's system voice takes no style direction.
    private var hasStyles: Bool {
        #if os(iOS)
        !model.demo
        #else
        true
        #endif
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Write what \(voice.name) should say…", text: $model.text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .lineLimit(2...9)
                .onSubmit { model.send() }
            if !model.text.isEmpty {
                LanguageMenu(
                    languages: model.languages, selected: model.textLanguage,
                    suffix: model.spoken == nil ? ", detected" : ""
                ) { model.spoken = $0 }
                .font(.caption)
            } else if let note = model.note {
                Text(note).font(.caption).foregroundStyle(Theme.muted)
            }
            if model.showStyle {
                TextField("Style, for example: calm, a bit slower", text: $model.style)
                    .textFieldStyle(.roundedBorder)
                Text("With a style, cloning skips your transcripts and may sound less like you.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            HStack(spacing: 10) {
                #if os(macOS)  // The iPhone uses the Mac's default model.
                Menu {
                    ForEach(model.models) { item in
                        Button("\(item.label) · \(String(format: "%.1f", item.downloadGb)) GB\(item.tested ? "" : " · untested")") {
                            model.choose(model: item.id)
                        }
                    }
                } label: {
                    Text(model.selectedModel?.label ?? "Model")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                #endif
                if hasStyles {
                    Button(model.showStyle ? "Remove style" : "Add style") {
                        model.showStyle.toggle()
                        if !model.showStyle { model.style = "" }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.muted)
                    .disabled(model.selectedModel?.styles == false)
                }
                #if os(iOS)
                if model.canSurprise {
                    Button("Surprise me", systemImage: "sparkles") { model.surprise() }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                }
                #endif
                Spacer()
                #if os(macOS)
                Text("⌥Return for a new line").font(.caption).foregroundStyle(Theme.muted)
                #endif
                micButton
                sendButton
            }
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line))
        .shadow(color: .black.opacity(0.06), radius: 10, y: 3)
        .animation(.snappy(duration: 0.2), value: model.showStyle)
    }

    /// Hold to dictate the script; the words land in the box as they are heard.
    private var micButton: some View {
        Image(systemName: model.dictating ? "mic.fill" : "mic")
            .font(.system(size: 15))
            .foregroundStyle(model.dictating ? Theme.accent : Theme.muted)
            .frame(width: 30, height: 30)
            .background(Theme.accent.opacity(model.dictating ? 0.18 : 0), in: Circle())
            .contentShape(Circle())
            .holdToRecord(start: { model.startRecording(for: .dictation) }, stop: model.stopRecording)
            .accessibilityLabel(model.dictating ? "Stop dictating" : "Dictate the script")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.dictating ? model.stopRecording() : model.startRecording(for: .dictation) }
    }

    private var sendButton: some View {
        let empty = model.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return Button {
            if model.generating {
                Task { await model.cancel() }
            } else {
                #if os(iOS)
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                #endif
                model.send()
            }
        } label: {
            Image(systemName: model.generating ? "stop.fill" : "arrow.up")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Theme.accent.opacity(!model.generating && (empty || !voice.ready || model.finishingDictation) ? 0.35 : 1), in: Circle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .disabled(!model.generating && (empty || !voice.ready || model.finishingDictation))
        .accessibilityLabel(model.generating ? "Stop after this sentence" : "Generate speech")
    }
}

private struct TurnView: View {
    let model: AppModel
    let turn: Turn

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(turn.text)
                .textSelection(.enabled)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Theme.bubble, in: RoundedRectangle(cornerRadius: 14))
                .frame(maxWidth: .infinity, alignment: .trailing)
                #if os(macOS)
                .padding(.leading, 80)
                #else
                .padding(.leading, 40)
                #endif
            reply
        }
    }

    private var reply: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !turn.sentences.isEmpty {
                sentences
                #if os(macOS)
                Waveform(levels: turn.peaks, slots: 96, fill: true)
                #else
                Waveform(levels: turn.peaks, slots: 64, fill: true)  // 96 bars are wider than a phone.
                #endif
            }
            if !turn.finished {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(status).shimmering()
                }
                .foregroundStyle(Theme.muted)
            }
            if let error = turn.error {
                Text(error).foregroundStyle(Theme.accent).textSelection(.enabled)
            }
            actions
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.easeOut(duration: 0.25), value: turn.sentences.count)
    }

    /// Sentences appear as they are made; the one being heard is marked.
    private var sentences: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(turn.sentences.enumerated()), id: \.offset) { index, sentence in
                Text(sentence)
                    .font(Theme.serif(17))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(
                        Theme.accent.opacity(turn.playing == index ? 0.18 : 0),
                        in: RoundedRectangle(cornerRadius: 6))
                    .transition(.opacity.combined(with: .offset(y: 6)))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: turn.playing)
    }

    @ViewBuilder private var actions: some View {
        #if os(iOS)
        if !turn.clips.isEmpty { ClipControls(model: model, turn: turn) }
        #else
        if !turn.clips.isEmpty {
            HStack(spacing: 4) {
                let playing = turn.playing.map { $0 < turn.clips.count } ?? false
                IconButton(symbol: playing ? "stop.fill" : "play.fill", label: playing ? "Stop" : "Play") {
                    playing ? model.stopPlaying() : model.replay(turn)
                }
                if let file = turn.file {
                    IconButton(symbol: "folder", label: "Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([file])
                    }
                    IconButton(symbol: "doc.on.doc", label: "Copy file path") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(file.path, forType: .string)
                    }
                }
                if let duration = turn.duration {
                    Text("\(turn.voiceName) · \(duration, specifier: "%.1f") s").font(.caption).foregroundStyle(Theme.muted)
                }
            }
        }
        #endif
    }

    private var status: String {
        #if os(iOS)
        if model.demo { return "Speaking…" }  // The system voice; there is no engine to wait for.
        #endif
        switch model.progress?.stage {
        case "downloading":
            let size = model.progress?.gb ?? 0
            guard let done = model.progress?.doneGb else { return String(format: "Downloading the model (%.1f GB). This happens once.", size) }
            return String(format: "Downloading the model: %.1f of %.1f GB. This happens once.", min(done, size), size)
        case "loading": return "Loading the model…"
        case "speaking": return "Speaking sentence \((model.progress?.done ?? 0) + 1) of \(model.progress?.total ?? 1)…"
        default: return "Waiting for the engine…"
        }
    }
}

private extension View {
    /// A slow pulse for text that describes ongoing work.
    func shimmering() -> some View {
        phaseAnimator([1.0, 0.45]) { content, opacity in
            content.opacity(opacity)
        } animation: { _ in .easeInOut(duration: 0.8) }
    }
}
