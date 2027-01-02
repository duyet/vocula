import SwiftUI

/// The top of an iPhone's screen: every voice in a row, one tap away, and Settings beside them.
struct VoiceBar: View {
    let model: AppModel
    @Namespace private var row

    var body: some View {
        HStack(spacing: 0) {
            ScrollViewReader { place in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if model.standalone {
                            chip(.builtIn, chosen: true) {}.accessibilityLabel("Built-in voice, on this \(device)")
                        }
                        ForEach(model.voices) { voice in
                            chip(voice, chosen: !model.standalone && voice.id == model.selection) { model.open(voice) }
                                .accessibilityLabel("\(voice.name), \(voice.detail(model))")
                                .contextMenu {
                                    Button("Add audio", systemImage: "mic") {
                                        model.selection = voice.id
                                        model.addAudio()
                                    }
                                    Button("Delete voice…", systemImage: "trash", role: .destructive) { model.deleting = voice.id }
                                }
                        }
                        Button(action: model.beginNewVoice) { Label("New voice", systemImage: "plus") }
                            .buttonStyle(Choice(chosen: false, row: row))
                    }
                    .padding(.leading, 14).padding(.trailing, 20)
                }
                .mask {
                    HStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 20)
                    }
                }
                .onChange(of: model.selection, initial: true) {
                    guard let chosen = model.selection, !model.standalone else { return }
                    withAnimation(Theme.move) { place.scrollTo(chosen) }
                }
            }
            if let voice = model.voice, !model.standalone {
                IconButton(symbol: "waveform.badge.mic", label: "Add audio to \(voice.name)", action: model.addAudio)
            }
            IconButton(symbol: "gearshape", label: "Settings", action: model.showSettings)
        }
        .font(.body)
        .padding(.trailing, 8)
        .frame(height: 48)
        .animation(Theme.move, value: model.selection)
        .animation(Theme.move, value: model.voices.map(\.id))
    }

    private func chip(_ voice: Voice, chosen: Bool, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 7) {
                VoiceDot(palette: model.palette(of: voice), size: 20)
                Text(voice.name)
                // Without a Mac it cannot speak: a tap opens its recordings.
                if model.standalone, voice.id != Voice.builtIn.id {
                    Image(systemName: "mic").font(.caption).foregroundStyle(Theme.muted)
                }
            }
            .padding(.leading, -5)
        }
        .buttonStyle(Choice(chosen: chosen, row: row))
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .id(voice.id)
    }
}

extension Voice {
    /// "14 s recorded"
    @MainActor func detail(_ model: AppModel) -> String {
        if model.standalone { return "\(Int(cleanSeconds)) s recorded" }
        return ready ? "\(Int(cleanSeconds)) s of clean speech" : "Needs a clean reading"
    }
}

/// The voices in the sidebar of an iPad.
struct VoiceRows: View {
    let model: AppModel

    var body: some View {
        if model.standalone {
            Section {
                row(.builtIn, "On this \(device)", chosen: !model.browsing && model.tab == .speak) {
                    model.browsing = false
                    model.creating = false
                    model.tab = .speak
                }
            }
        }
        Section {
            ForEach(model.voices) { voice in
                row(voice, voice.detail(model), chosen: !model.browsing && !model.creating && voice.id == model.selection && (!model.standalone || model.tab == .teach)) {
                    model.open(voice)
                }
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) { model.deleting = voice.id }
                }
                .contextMenu {
                    Button("Delete voice…", systemImage: "trash", role: .destructive) { model.deleting = voice.id }
                }
            }
            if model.creating { row(.new(model.newName), "New", chosen: !model.browsing) { model.browsing = false } }
            Button(action: model.beginNewVoice) {
                Label {
                    Text("New voice")
                } icon: {
                    Image(systemName: "plus").fontWeight(.semibold).foregroundStyle(Theme.accentText)
                        .frame(width: 30, height: 30).background(Theme.accent.opacity(0.12), in: Circle())
                }
            }
            .foregroundStyle(Theme.ink)
        } header: {
            Text(model.standalone ? "Your recordings" : "Voices")
        }
    }

    private func row(_ voice: Voice, _ detail: String, chosen: Bool, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 10) {
                VoiceDot(palette: model.palette(of: voice))
                VStack(alignment: .leading, spacing: 1) {
                    Text(voice.name).lineLimit(1)
                    Text(detail).font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .foregroundStyle(Theme.ink)
        .listRowBackground(
            RoundedRectangle(cornerRadius: 12).fill(chosen ? Theme.ink.opacity(0.08) : .clear).padding(.horizontal, 10))
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
