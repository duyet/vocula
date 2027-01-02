import SwiftUI
import UIKit

/// Play, effect and export under a finished clip.
struct ClipControls: View {
    let model: AppModel
    let turn: Turn

    var body: some View {
        let playing = turn.playing.map { $0 < turn.clips.count } ?? false
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Button { playing ? model.stopPlaying() : model.play(turn) } label: {
                    Image(systemName: playing ? "stop.fill" : "play.fill")
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Theme.accent, in: Circle())
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(playing ? "Stop" : "Play")
                Waveform(levels: turn.peaks, slots: 32, fill: true)
                Spacer(minLength: 0)
                if turn.file != nil { export.disabled(model.rendering != nil) }
            }
            if turn.file != nil { effects }
            if let duration = turn.duration {
                Text(model.rendering == turn.id
                    ? "Preparing…" : "\(turn.voiceName) · \(String(format: "%.1f", duration)) s")
                    .font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
            }
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line))
    }

    private var effects: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(VoiceEffect.allCases, id: \.self) { effect in
                    let chosen = effect == turn.effect
                    Button { model.choose(effect, for: turn.id) } label: {
                        Text(effect.rawValue)
                            .font(.callout)
                            .foregroundStyle(chosen ? .white : Theme.ink)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(chosen ? Theme.accent : Theme.bubble, in: Capsule())
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Effect: \(effect.rawValue)")
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
        }
        .disabled(model.rendering != nil)
    }

    /// The share sheet includes "Save to Files", so one list covers sharing and saving.
    private var export: some View {
        Menu {
            Section("Share or save to Files") {
                Button("M4A, smaller") { share(.m4a) }
                Button("WAV, full quality") { share(.wav) }
            }
        } label: {
            Image(systemName: "square.and.arrow.up").font(.title3).frame(width: 44, height: 44)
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
