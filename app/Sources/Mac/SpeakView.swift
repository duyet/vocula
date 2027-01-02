import SwiftUI
import UniformTypeIdentifiers

/// Type, and hear it. The voice is at the top, and its words light up as they are said.
struct SpeakView: View {
    @Bindable var model: AppModel
    let voice: Voice

    var body: some View {
        GeometryReader { space in
            ScrollView {
                VStack(spacing: 20) {
                    VoiceOrb(
                        palette: model.palette(of: voice), form: voice.ready ? 1 : 0,
                        active: model.onStage?.sounding == true, level: model.player.level(at:))
                        .frame(width: 180, height: 180)
                    if let turn = model.onStage { stage(turn) } else { invitation }
                    if !model.earlier.isEmpty { earlier }
                }
                .frame(maxWidth: 680)
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity, minHeight: model.earlier.isEmpty ? space.size.height : nil)
                .animation(Theme.move, value: model.onStage?.id)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if voice.ready {
                VStack(spacing: 10) {
                    download
                    composer
                }
                .frame(maxWidth: 820)
                .padding(.horizontal, 24).padding(.bottom, 20).padding(.top, 8)
            }
        }
    }

    private var invitation: some View {
        VStack(spacing: 16) {
            Text(voice.ready ? "What should \(voice.name) say?" : "\(voice.name) needs one clean line")
                .font(Theme.display(26)).tracking(-0.4).multilineTextAlignment(.center)
            if !voice.ready {
                Button("Add audio", systemImage: "mic.fill", action: model.addAudio).buttonStyle(Pill(prominent: true))
            }
        }
    }

    // MARK: The clip on screen

    private func stage(_ turn: Turn) -> some View {
        let words = SpokenWords(turn: turn, began: model.player.began)
        return VStack(spacing: 16) {
            words
                .font(Theme.display(words.size))
                .tracking(-0.4)
                .lineSpacing(3)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                // Never over what the person has typed since.
                .onTapGesture { if turn.finished, model.text.isEmpty { model.edit(turn) } }
                .help("Click to put the words back in the box")
                .accessibilityAddTraits(.isButton)
            if !turn.finished, model.progress?.stage != "downloading" {
                HStack(spacing: 10) {
                    ForkMark(size: 24, humming: true).frame(width: 30, height: 30)
                    Text(model.stage)
                }
                .foregroundStyle(Theme.muted)
                .transition(.opacity)
            }
            if let error = turn.error { Text(error).foregroundStyle(Theme.record).textSelection(.enabled) }
            if !turn.clips.isEmpty {
                HStack(spacing: 10) {
                    ClipPlayer(model: model, turn: turn)
                    if let file = turn.file { export(turn, file) }
                }
                .transition(.opacity.combined(with: .offset(y: 16)))
            }
        }
        .animation(Theme.move, value: turn.clips.isEmpty)
        .animation(Theme.move, value: turn.finished)
    }

    private func export(_ turn: Turn, _ file: URL) -> some View {
        Menu {
            Button("Save as M4A, smaller…") { save(turn, .m4a) }
            Button("Save as WAV, full quality…") { save(turn, .wav) }
            Divider()
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            Button("Copy file path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(file.path, forType: .string)
            }
        } label: {
            Label("Export", systemImage: "square.and.arrow.up")
        }
        .menuStyle(.button)
        .buttonStyle(Pill())
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(model.rendering != nil)
    }

    private func save(_ turn: Turn, _ format: AudioFormat) {
        Task {
            guard let clip = await model.render(turn.id, as: format) else { return }
            let panel = NSSavePanel()
            panel.nameFieldStringValue = clip.lastPathComponent
            panel.allowedContentTypes = [format == .m4a ? .mpeg4Audio : .wav]
            panel.message = "Tell people it was made, not recorded."
            guard panel.runModal() == .OK, let place = panel.url else { return }
            do {
                // Not by moving the clip: the sandbox allows writing to this one place only.
                try Data(contentsOf: clip).write(to: place)
            } catch {
                model.error = error.localizedDescription
            }
        }
    }

    private var earlier: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Earlier").font(.callout.weight(.semibold)).foregroundStyle(Theme.muted).padding(.bottom, 4)
            ForEach(model.earlier) { turn in
                Button { model.play(turn) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "play.fill").font(.footnote).foregroundStyle(Theme.accentText)
                        Text(turn.text).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        if let duration = turn.duration {
                            Text("\(duration, specifier: "%.1f") s").monospacedDigit().foregroundStyle(Theme.muted)
                        }
                    }
                    .frame(height: 32)
                    .contentShape(Rectangle())
                }
                .buttonStyle(Press())
                .disabled(turn.clips.isEmpty)
            }
        }
        .padding(.top, 12)
    }

    // MARK: The box

    /// The voice model comes with the first clip, and only once. Typing goes on meanwhile.
    @ViewBuilder private var download: some View {
        if let progress = model.progress, progress.stage == "downloading", let size = progress.gb {
            let done = min(progress.doneGb ?? 0, size)
            VStack(alignment: .leading, spacing: 7) {
                Text(String(format: "Getting the voice model, %.1f of %.1f GB", done, size)).monospacedDigit()
                    .font(.callout).foregroundStyle(Theme.muted)
                ProgressView(value: done, total: max(size, 0.1)).progressViewStyle(.linear)
            }
            .padding(.horizontal, 6)
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(model.dictating ? "Listening…" : "Type what you want to hear", text: $model.text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 16))
                .lineLimit(1...9)
                .onSubmit { model.send() }
                .padding(.horizontal, 6).padding(.top, 2)
            if let note = model.note, model.text.isEmpty {
                Text(note).font(.callout).foregroundStyle(Theme.muted).padding(.horizontal, 6)
            }
            if model.showingOptions { options.transition(.opacity) }
            HStack(spacing: 10) {
                Button { model.showingOptions.toggle() } label: {
                    HStack(spacing: 4) {
                        Text("Options")
                        Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                            .rotationEffect(.degrees(model.showingOptions ? 180 : 0))
                    }
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 6).frame(height: 32).contentShape(Rectangle())
                }
                .buttonStyle(Press())
                .accessibilityValue(model.showingOptions ? "Open" : "Closed")
                Button(model.dictating ? "Stop" : "Dictate", systemImage: model.dictating ? "stop.fill" : "mic") {
                    model.dictating ? model.stopRecording() : model.startRecording(for: .dictation)
                }
                .buttonStyle(Pill(prominent: model.dictating, color: Theme.record))
                .disabled(model.generating)
                Spacer()
                Text("⌥Return for a new line").font(.callout).foregroundStyle(Theme.muted).lineLimit(1)
                speak
            }
        }
        .padding(10)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Theme.line))
        .shadow(color: .black.opacity(0.08), radius: 16, y: 8)
        .animation(Theme.move, value: model.showingOptions)
    }

    private var speak: some View {
        Button(model.generating ? "Stop" : "Speak", systemImage: model.generating ? "stop.fill" : "play.fill") {
            if model.generating { Task { await model.cancel() } } else { model.send() }
        }
        .buttonStyle(Pill(prominent: true))
        .disabled(!model.generating && (
            model.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.recording || model.finishingDictation))
        .accessibilityLabel(model.generating ? "Stop after this sentence" : "Speak")
    }

    /// What is not needed every time.
    private var options: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 10) {
                field("Language") {
                    LanguageMenu(
                        languages: model.languages, selected: model.textLanguage,
                        suffix: model.spoken == nil && !model.text.isEmpty ? ", detected" : ""
                    ) { model.spoken = $0 }
                }
                field("Style") {
                    TextField("Calm, a bit slower", text: $model.style).textFieldStyle(.plain)
                        .disabled(model.selectedModel?.styles == false)
                }
                field("Effect") {
                    Menu(model.effect.rawValue) {
                        ForEach(VoiceEffect.allCases, id: \.self) { effect in
                            Button(effect.rawValue) { model.choose(effect) }
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .disabled(model.rendering != nil)
                }
            }
            if model.selectedModel?.styles == false {
                Text("This voice model takes no style.").font(.callout).foregroundStyle(Theme.muted)
            } else if !model.style.isEmpty {
                Text("With a style, cloning skips your transcripts and may sound less like you.")
                    .font(.callout).foregroundStyle(Theme.muted)
            }
        }
        .padding(.horizontal, 6)
    }

    private func field(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.callout.weight(.medium))
            content()
                .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                .padding(.horizontal, 11)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.line))
        }
        .accessibilityElement(children: .contain)
    }
}
