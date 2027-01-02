import SwiftUI
import UIKit

/// Play, effects and sharing under a clip.
struct ClipControls: View {
    let model: AppModel
    let turn: Turn
    @State private var sharing = false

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
                    Text(model.rendering == turn.id ? "…" : String(format: "%d:%02d", Int(duration.rounded()) / 60, Int(duration.rounded()) % 60))
                        .font(.footnote).monospacedDigit().foregroundStyle(Theme.muted)
                }
            }
            .padding(.leading, 8).padding(.trailing, 18).padding(.vertical, 8)
            .background(Theme.surface, in: Capsule())
            .overlay(Capsule().stroke(Theme.line))
            if turn.file != nil { effects }
            if turn.file != nil {
                Button { sharing = true } label: {
                    Label("Share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                }
                .buttonStyle(Pill())
                .disabled(model.rendering != nil)
            }
        }
        .sheet(isPresented: $sharing) { ShareSheet(model: model, turn: turn) }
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
}

private struct ShareSheet: View {
    let model: AppModel
    let turn: Turn
    @State private var format = AudioFormat.m4a
    @State private var height = 300.0

    var body: some View {
        VStack(spacing: 12) {
            Text("Share the clip").font(.headline)
            Picker("Format", selection: $format) {
                Text("M4A, smaller").tag(AudioFormat.m4a)
                Text("WAV, full quality").tag(AudioFormat.wav)
            }
            .pickerStyle(.segmented)
            Button { export { UIActivityViewController(activityItems: [$0], applicationActivities: nil) } } label: {
                Label("Share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
            }
            .buttonStyle(Pill(prominent: true))
            Button { export { UIDocumentPickerViewController(forExporting: [$0], asCopy: true) } } label: {
                Label("Save to Files", systemImage: "folder").frame(maxWidth: .infinity)
            }
            .buttonStyle(Pill())
            Text("Tell people it was made, not recorded.").font(.footnote).foregroundStyle(Theme.muted)
        }
        .disabled(model.rendering != nil)
        .padding(.horizontal, 20)
        .padding(.top, 28)
        .padding(.bottom, 12)
        .foregroundStyle(Theme.ink)
        .fixedSize(horizontal: false, vertical: true)
        .background(GeometryReader { space in Color.clear.onAppear { height = space.size.height } })
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.background)
    }

    private func export(_ screen: @escaping (URL) -> UIViewController) {
        Task {
            guard let file = await model.render(turn.id, as: format),
                  let window = UIApplication.shared.connectedScenes
                      .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first,
                  var top = window.rootViewController
            else { return }
            while let next = top.presentedViewController { top = next }
            let next = screen(file)
            // An iPad needs to know where the sheet points.
            next.popoverPresentationController?.sourceView = top.view
            next.popoverPresentationController?.sourceRect = CGRect(
                x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
            top.present(next, animated: true)
        }
    }
}
