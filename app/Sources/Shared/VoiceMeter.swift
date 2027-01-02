import SwiftUI

/// A half circle that fills with speech around the voice, which gains its colours on the way.
struct VoiceMeter: View {
    let model: AppModel
    let voice: Voice
    /// Seconds of the take being recorded, drawn pale until it has passed the checks.
    let pending: Double
    let width: CGFloat

    private var minimum: Double { voice.minSeconds ?? 5 }
    private var best: Double { voice.bestSeconds ?? 12 }
    private var seconds: Double { voice.cleanSeconds }

    private var caption: String {
        if model.standalone { return "recorded" }
        return seconds >= best ? "clean speech, best" : seconds >= minimum ? "clean speech, good" : "clean speech"
    }

    var body: some View {
        VStack(spacing: 2) {
            ZStack(alignment: .top) {
                gauge.frame(width: width, height: width / 2 + 6).padding(.top, 20)
                VoiceOrb(
                    palette: model.palette(of: voice), form: min(1, (seconds + pending) / best), active: model.recording,
                    level: { model.recording ? Double(model.levels.last ?? 0) : model.player.level(at: $0) })
                    .frame(width: width * 0.7)
                    .padding(.top, 20 + width * 0.15)
                marks
            }
            .frame(width: width)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(Int(seconds + pending)) s").font(Theme.display(26)).monospacedDigit()
                    .contentTransition(.numericText())
                Text(caption).font(Theme.note).foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Int(seconds)) seconds \(caption). Good from \(Int(minimum)) seconds, best from \(Int(best)).")
    }

    private var gauge: some View {
        let style = StrokeStyle(lineWidth: 10, lineCap: .round)
        let filled = min(1, seconds / best), coming = min(1, (seconds + pending) / best)
        return ZStack {
            Arc(fraction: 1, inset: 6).stroke(Theme.bubble, style: style)
            if pending > 0 { Arc(fraction: coming, inset: 6).stroke(Theme.accent.opacity(0.45), style: style) }
            if filled > 0 { Arc(fraction: filled, inset: 6).stroke(Theme.accent, style: style) }
            Tick(fraction: minimum / best, inset: 10).stroke(Theme.ink, lineWidth: 2)
        }
        .animation(Theme.fill, value: filled)
        .animation(.linear(duration: 0.1), value: coming)
    }

    private var marks: some View {
        ZStack {
            Text("good from \(Int(minimum)) s").frame(maxWidth: .infinity, alignment: .leading)
                .offset(x: -width * 0.02)
            Text("best \(Int(best)) s").frame(maxWidth: .infinity, alignment: .trailing)
                .offset(x: width * 0.06, y: width / 2 + 34)
            Text("0 s").frame(maxWidth: .infinity, alignment: .leading).offset(y: width / 2 + 34)
        }
        .font(Theme.small).foregroundStyle(Theme.muted)
    }
}

extension Voice {
    /// Not made until its first recording.
    static func new(_ name: String) -> Voice {
        Voice(id: "", name: name, takes: [], cleanSeconds: 0, ready: false, reference: [:])
    }

    /// "41 s, best"
    var amount: String {
        "\(Int(cleanSeconds)) s" + (cleanSeconds >= bestSeconds ?? 12 ? ", best" : cleanSeconds >= minSeconds ?? 5 ? ", good" : "")
    }

    /// "The voice and its 4 recordings."
    var belongings: String { "The voice and its \(takes.count == 1 ? "recording" : "\(takes.count) recordings")." }
}
