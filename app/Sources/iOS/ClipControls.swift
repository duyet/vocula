import SwiftUI
import UIKit

/// Play, effect and export under a finished clip.
struct ClipControls: View {
    let model: AppModel
    let turn: Turn

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 16) {
                let playing = turn.playing.map { $0 < turn.clips.count } ?? false
                IconButton(symbol: playing ? "stop.fill" : "play.fill", label: playing ? "Stop" : "Play") {
                    playing ? model.stopPlaying() : model.play(turn)
                }
                if turn.file != nil {
                    if model.rendering == turn.id {
                        ProgressView().controlSize(.small)
                        Text(turn.effect == .normal ? "Preparing…" : "Making \(turn.effect.rawValue)…")
                            .foregroundStyle(Theme.muted)
                    } else {
                        effects
                    }
                    export.disabled(model.rendering != nil)
                }
            }
            .frame(minHeight: 36)
            if let duration = turn.duration {
                Text("\(turn.voiceName) · \(duration, specifier: "%.1f") s")
                    .font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
            }
        }
        .font(.callout)
    }

    private var effects: some View {
        Menu {
            ForEach(VoiceEffect.allCases, id: \.self) { effect in
                Button { model.choose(effect, for: turn.id) } label: {
                    if effect == turn.effect {
                        Label(effect.rawValue, systemImage: "checkmark")
                    } else {
                        Text(effect.rawValue)
                    }
                }
            }
        } label: {
            Text("Effect: \(turn.effect.rawValue)").lineLimit(1)
        }
    }

    /// The share sheet includes "Save to Files", so one list covers sharing and saving.
    private var export: some View {
        Menu {
            Section("Share or save to Files") {
                Button("M4A, smaller") { share(.m4a) }
                Button("WAV, full quality") { share(.wav) }
            }
        } label: {
            Label("Export", systemImage: "square.and.arrow.up")
        }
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
