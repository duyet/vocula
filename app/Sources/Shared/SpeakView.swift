import SwiftUI

struct SpeakView: View {
    @Bindable var model: AppModel
    let voice: Voice

    var body: some View {
        VStack(spacing: 0) {
            if model.thread.isEmpty {
                #if os(iOS)
                invitation
                #else
                Spacer()
                question
                Spacer()
                #endif
            } else {
                thread
            }
            composer.frame(maxWidth: 680)
                #if os(macOS)
                .padding(.horizontal, 24).padding(.bottom, 18)
                #else
                .padding(.horizontal, 16).padding(.bottom, 12)
                #endif
        }
        .frame(maxWidth: .infinity)
    }

    private var question: some View {
        Text(voice.ready ? "What should \(name) say?" : "Record one clean line in Teach first.")
            .font(Theme.serif(30))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 30)
    }

    private var name: String {
        #if os(iOS)
        if model.standalone { return "your \(UIDevice.current.model)" }
        #endif
        return voice.name
    }

    #if os(iOS)
    /// The empty screen: one tap on a line is enough to hear something.
    private var invitation: some View {
        GeometryReader { space in
            ScrollView {
                VStack(spacing: 24) {
                    question
                    if voice.ready {
                        VStack(spacing: 10) {
                            ForEach(model.suggestions, id: \.self) { line in
                                Button { model.say(line) } label: { suggestion(line) }.buttonStyle(.plain)
                            }
                        }
                    }
                    if model.standalone {
                        Text("Tap a line to hear it in the built-in voice.")
                            .font(.caption).foregroundStyle(Theme.muted)
                    }
                }
                .frame(maxWidth: 520)
                .padding(16)
                .frame(maxWidth: .infinity, minHeight: space.size.height)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private func suggestion(_ line: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(Theme.accent)
            Text(line).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
        .contentShape(Rectangle())
    }
    #endif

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
                #if os(macOS)
                .padding(24)
                #else
                .padding(16)
                #endif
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

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(model.standalone ? "Type something…" : "Write what \(name) should say…", text: $model.text, axis: .vertical)
                .textFieldStyle(.plain)
                #if os(macOS)
                .font(.system(size: 15))
                .lineLimit(2...9)
                #else
                .lineLimit(1...6)
                #endif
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
                if !model.standalone {  // The built-in voice takes no style direction.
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

    /// The size of the round buttons: a pointer's on the Mac, a finger's on iOS.
    private var button: CGFloat {
        #if os(macOS)
        30
        #else
        44
        #endif
    }

    /// Hold to dictate the script; the words land in the box as they are heard.
    private var micButton: some View {
        Image(systemName: model.dictating ? "mic.fill" : "mic")
            .font(.system(size: 15))
            .foregroundStyle(model.dictating ? Theme.accent : Theme.muted)
            .frame(width: button, height: button)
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
                .frame(width: button, height: button)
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
        if model.standalone { return "Speaking…" }  // There is no engine to wait for.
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
