import SwiftUI
import UIKit

/// Play, effects and export under a clip.
struct ClipControls: View {
    let model: AppModel
    let turn: Turn
    /// Called once the words are back in the box.
    let edit: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Button { turn.sounding ? model.stopPlaying() : model.play(turn) } label: {
                    Image(systemName: turn.sounding ? "stop.fill" : "play.fill")
                        .foregroundStyle(Theme.onAccent)
                        .frame(width: 44, height: 44)
                        .background(Theme.accent, in: Circle())
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(Press())
                .accessibilityLabel(turn.sounding ? "Stop playing" : "Play")
                ClipWave(model: model, turn: turn)
                if let duration = turn.duration {
                    Text(model.rendering == turn.id ? "…" : String(format: "%.1f s", duration))
                        .font(.footnote).monospacedDigit().foregroundStyle(Theme.muted)
                }
                if turn.file != nil { export.disabled(model.rendering != nil) }
            }
            .padding(.leading, 8).padding(.trailing, 6).padding(.vertical, 8)
            .background(Theme.surface, in: Capsule())
            .overlay(Capsule().stroke(Theme.line))
            if turn.file != nil { effects }
            if turn.finished, model.text.isEmpty {  // Never over what the person has typed since.
                Button("Change the words", systemImage: "pencil") {
                    model.edit(turn)
                    edit()
                }
                .linkStyle().font(.subheadline)
            }
        }
    }

    private var effects: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(VoiceEffect.allCases, id: \.self) { effect in
                    let chosen = effect == turn.effect
                    Button { model.choose(effect, for: turn.id) } label: {
                        Text(effect.rawValue)
                            .font(.subheadline.weight(chosen ? .semibold : .regular))
                            .foregroundStyle(chosen ? Theme.background : Theme.ink)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(chosen ? Theme.ink : .clear, in: Capsule())
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(Press())
                    .accessibilityLabel("Effect: \(effect.rawValue)")
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .defaultScrollAnchor(.center)
        .disabled(model.rendering != nil)
        .animation(Theme.move, value: turn.effect)
    }

    /// The share sheet includes "Save to Files", so one list covers sharing and saving.
    private var export: some View {
        Menu {
            Section("Share or save to Files") {
                Button("M4A, smaller") { share(.m4a) }
                Button("WAV, full quality") { share(.wav) }
            }
        } label: {
            Image(systemName: "square.and.arrow.up").foregroundStyle(Theme.ink).frame(width: 44, height: 44)
        }
        .accessibilityLabel("Export")
    }

    private func share(_ format: AudioFormat) {
        Task {
            guard let file = await model.render(turn.id, as: format),
                  let window = UIApplication.shared.connectedScenes
                      .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first,
                  var top = window.rootViewController
            else { return }
            while let next = top.presentedViewController { top = next }
            let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
            // An iPad needs to know where the sheet points.
            sheet.popoverPresentationController?.sourceView = top.view
            sheet.popoverPresentationController?.sourceRect = CGRect(
                x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
            top.present(sheet, animated: true)
        }
    }
}
