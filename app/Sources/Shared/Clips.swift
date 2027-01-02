import SwiftUI

/// Play, share and effects under a clip.
struct ClipControls: View {
    let model: AppModel
    let turn: Turn
    @Namespace private var row

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                ClipPlayer(model: model, turn: turn)
                if turn.file != nil { ShareButton(model: model, turn: turn).disabled(model.rendering != nil) }
            }
            if turn.file != nil { effects.transition(.opacity.combined(with: .offset(y: 10))) }
        }
        .animation(Theme.move, value: turn.effect)
        .animation(Theme.move, value: turn.file)
    }

    private var effects: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(VoiceEffect.allCases, id: \.self) { effect in
                    Button { choose(effect) } label: { Label(effect.rawValue, systemImage: effect.symbol) }
                        .buttonStyle(Choice(chosen: effect == turn.effect, row: row))
                        .accessibilityLabel("Effect: \(effect.rawValue)")
                        .accessibilityAddTraits(effect == turn.effect ? .isSelected : [])
                }
            }
            .padding(.horizontal, 1)  // Room for the outline.
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .disabled(model.rendering != nil)  // One at a time, or the second would stay silent.
    }

    private func choose(_ effect: VoiceEffect) {
        #if os(macOS)
        model.choose(effect)
        #else
        model.choose(effect, for: turn.id)
        #endif
    }
}

extension VoiceEffect {
    var symbol: String {
        switch self {
        case .normal: "person.wave.2"
        case .chipmunk: "hare"
        case .deep: "tortoise"
        case .cave: "mountain.2"
        case .radio: "radio"
        }
    }
}

/// The voice's other clips, newest first: play one, use its words again, share it or delete it.
struct ClipList: View {
    let model: AppModel

    var body: some View {
        if !model.earlier.isEmpty {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text("Your clips").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.muted)
                    .padding(.leading, 4).padding(.bottom, 6)
                ForEach(model.earlier) { turn in
                    row(turn).transition(.opacity.combined(with: .offset(y: -10)))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func row(_ turn: Turn) -> some View {
        HStack(spacing: 4) {
            Button { model.play(turn) } label: {
                HStack(spacing: 12) {
                    Image(systemName: turn.effect == .normal ? "play.fill" : turn.effect.symbol)
                        .font(.footnote.weight(.semibold)).foregroundStyle(Theme.accentText)
                        .frame(width: 32, height: 32)
                        .background(Theme.accent.opacity(0.12), in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text(turn.text).font(.callout).lineLimit(1)
                        Text(details(turn)).font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(Press())
            .disabled(turn.peaks.isEmpty)
            .accessibilityHint("Plays the clip")
            Menu { actions(turn) } label: { Tool(symbol: "ellipsis", color: Theme.muted) }
                .toolMenu()
                .accessibilityLabel("Clip options")
        }
        .contextMenu { actions(turn) }
    }

    private func details(_ turn: Turn) -> String {
        var parts = [turn.made.formatted(.relative(presentation: .named))]
        if let seconds = turn.duration { parts.append(clock(seconds)) }
        if turn.effect != .normal { parts.append(turn.effect.rawValue) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private func actions(_ turn: Turn) -> some View {
        Button("Use the words again", systemImage: "text.insert") { model.edit(turn) }
            .disabled(!model.text.isEmpty)  // Never over what the person is writing.
        if turn.file != nil { ShareActions(model: model, turn: turn) }
        Divider()
        Button("Delete", systemImage: "trash", role: .destructive) { model.delete(turn) }
    }
}

/// "0:07"
func clock(_ seconds: Double) -> String {
    let whole = Int(seconds.rounded())
    return String(format: "%d:%02d", whole / 60, whole % 60)
}
