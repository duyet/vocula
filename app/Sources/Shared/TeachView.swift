import SwiftUI

struct TeachView: View {
    @Bindable var model: AppModel
    let voice: Voice

    private var reference: [Take] {
        (voice.reference[model.language] ?? []).compactMap { id in voice.takes.first { $0.id == id } }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                reader
                if isDemo {
                    Text("Practice takes stay on this device. With a Mac, your best takes become your voice.")
                        .font(.caption).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                } else {
                    used
                }
                takes
            }
            .frame(maxWidth: 680)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
    }

    private var isDemo: Bool {
        #if os(iOS)
        model.demo
        #else
        false
        #endif
    }

    private var reader: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Line \(model.lineIndex + 1) of \(model.lines.count)").foregroundStyle(Theme.muted)
                Button("Skip") { model.skipLine() }.linkStyle().disabled(model.recording)
                Spacer()
                // Not .onChange: that would also fire for redo, and undo its choice of line.
                Picker("Language", selection: Binding(get: { model.language }, set: { model.chooseLanguage($0) })) {
                    Text("English").tag("en")
                    Text("Tiếng Việt").tag("vi")
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize().disabled(model.recording)
            }
            line
            Waveform(levels: model.levels)
            Circle()
                .fill(Theme.accent)
                .frame(width: 68, height: 68)
                .overlay(Image(systemName: "mic.fill").font(.title2).foregroundStyle(.white))
                .background(
                    Circle().fill(Theme.accent.opacity(0.18))
                        .frame(width: 68, height: 68)
                        .scaleEffect(model.recording ? 1.2 + CGFloat(model.levels.last ?? 0) * 0.5 : 1))
                .animation(.easeOut(duration: 0.1), value: model.levels)
                .holdToRecord(start: model.startRecording, stop: model.stopRecording)
                .accessibilityLabel(model.recording ? "Stop recording" : "Record")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { model.recording ? model.stopRecording() : model.startRecording() }
            Text(hint).font(.callout).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
        }
    }

    /// The line, with words lighting up as they are heard.
    private var line: some View {
        let heard = model.wordsHeard
        return model.line.split(separator: " ").enumerated()
            .reduce(Text("")) { text, word in
                let lit = !model.recording || !model.liveWords || word.offset < heard
                return text + Text((word.offset == 0 ? "" : " ") + word.element)
                    .foregroundColor(lit ? Theme.ink : Theme.muted.opacity(0.45))
            }
            .font(Theme.serif(28))
            .multilineTextAlignment(.center)
            .lineSpacing(5)
            .contentTransition(.opacity)
            .animation(.easeInOut(duration: 0.18), value: heard)
            .frame(minHeight: 78)
    }

    private var hint: String {
        if model.recording {
            return model.liveWords ? "Listening… let go to save" : "Recording… live words are off for this language"
        }
        #if os(macOS)
        return model.note ?? "Hold the microphone, or ⌃⌥R from any app."
        #else
        return model.note ?? "Hold the microphone and read the line."
        #endif
    }

    @ViewBuilder private var used: some View {
        let seconds = reference.reduce(0) { $0 + $1.quality.seconds }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("What the model hears").font(Theme.serif(16))
                    Text(reference.isEmpty
                        ? "Nothing yet. Record one line."
                        : String(format: "%.1f s of about 12 s used · %.1f clean seconds recorded", seconds, voice.cleanSeconds))
                        .font(.caption).foregroundStyle(Theme.muted)
                }
                Spacer()
                Button("Hear a test sentence") { model.hearTest() }.disabled(!voice.ready || model.generating)
            }
            GeometryReader { space in
                HStack(spacing: 3) {
                    ForEach(reference) { take in
                        Text(String(format: "%.1f s", take.quality.seconds))
                            .font(.caption.monospacedDigit()).foregroundStyle(.white)
                            .frame(width: max(34, (space.size.width - 40) * take.quality.seconds / max(seconds, 12)), height: 26)
                            .background(Theme.accent.opacity(0.85), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(Theme.bubble, in: RoundedRectangle(cornerRadius: 6))  // The 12 s to fill.
                .animation(.snappy, value: voice.reference[model.language])
            }
            .frame(height: 26)
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
    }

    private var takes: some View {
        VStack(spacing: 0) {
            ForEach(voice.takes.reversed()) { take in
                HStack(spacing: 8) {
                    IconButton(symbol: "play.fill", label: "Play take") { model.playTake(take.path) }
                    let used = reference.contains(where: { $0.id == take.id })
                    VStack(alignment: .leading) {
                        #if os(macOS)
                        Text(take.transcript).lineLimit(1)
                        #else
                        Text(take.transcript).lineLimit(2)
                        #endif
                        if let issue = take.quality.issue {
                            Text(issue).font(.caption).foregroundStyle(Theme.accent)
                        }
                        #if os(iOS)
                        if used { Text("in reference").font(.caption).foregroundStyle(Theme.muted) }
                        #endif
                    }
                    Spacer()
                    #if os(macOS)
                    if used { Text("in reference").font(.caption).foregroundStyle(Theme.muted) }
                    #endif
                    if !isDemo {
                        Text("\(take.quality.score)").font(.callout.monospacedDigit()).help("Take quality out of 100")
                    }
                    IconButton(symbol: "arrow.counterclockwise", label: "Record this line again") { model.redo(take) }
                    IconButton(symbol: "trash", label: "Delete take") { Task { await model.delete(take) } }
                }
                .padding(.vertical, 5)
                Divider()
            }
        }
    }
}

private extension View {
    /// Record for as long as the finger or mouse button stays down.
    func holdToRecord(start: @escaping () -> Void, stop: @escaping () -> Void) -> some View {
        #if os(macOS)
        gesture(DragGesture(minimumDistance: 0).onChanged { _ in start() }.onEnded { _ in stop() })
        #else
        // Unlike a drag, this also reports the release when scrolling takes the touch over.
        onLongPressGesture(minimumDuration: .infinity, maximumDistance: .infinity, perform: {}) { pressing in
            pressing ? start() : stop()
        }
        #endif
    }
}
