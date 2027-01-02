import SwiftUI

/// How much speech a voice has to go on, in words a person can act on.
struct Amount {
    let seconds: Double
    let minimum: Double
    let best: Double
    let recording: Bool

    init(_ voice: Voice, pending: Double = 0, recording: Bool = false) {
        seconds = voice.cleanSeconds + pending
        minimum = voice.minSeconds ?? 5
        best = voice.bestSeconds ?? 12
        self.recording = recording
    }

    var enough: Bool { seconds >= best }
    var part: Double { min(1, seconds / best) }

    var advice: String {
        if recording { return enough ? "Great, you can stop" : seconds >= minimum ? "Good, a little more" : "Keep going" }
        if seconds == 0 { return "Nothing recorded yet" }
        return enough ? "Great, that is enough" : seconds >= minimum ? "Good, more is better" : "A little more is needed"
    }
}

/// A half circle that fills with speech around the voice, which gains its colours on the way.
struct VoiceMeter: View {
    let model: AppModel
    let voice: Voice
    let width: CGFloat

    var body: some View {
        let amount = Amount(voice), step = voice.nextStep(in: model.heardIn)
        let style = StrokeStyle(lineWidth: 9, lineCap: .round)
        VStack(spacing: 4) {
            ZStack(alignment: .top) {
                ZStack {
                    Arc(fraction: 1, inset: 6).stroke(Theme.bubble, style: style)
                    if amount.part > 0 { Arc(fraction: amount.part, inset: 6).stroke(Theme.accent, style: style) }
                }
                .frame(width: width, height: width / 2 + 6)
                .animation(Theme.fill, value: amount.part)
                VoiceOrb(
                    palette: model.palette(of: voice), form: amount.part, active: false,
                    level: { model.player.level(at: $0) })
                    .frame(width: width * 0.68)
                    .padding(.top, width * 0.15)
            }
            .frame(width: width)
            Group {
                Text(step.title(voice)).font(.headline).contentTransition(.opacity)
                Text(step.reason ?? "\(Int(amount.seconds)) s \(model.standalone ? "recorded" : "of speech that can be used")")
                    .font(.subheadline).monospacedDigit().foregroundStyle(Theme.muted)
                    .contentTransition(.numericText())
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
        .animation(Theme.move, value: step)
        .accessibilityElement(children: .combine)
    }
}

/// The same while one reads, in a line, so that the text has the room.
struct ReadingMeter: View {
    let model: AppModel
    let voice: Voice

    var body: some View {
        let amount = Amount(voice, pending: model.recording ? model.recorded : 0, recording: model.recording)
        HStack(spacing: 12) {
            VoiceOrb(
                palette: model.palette(of: voice), form: amount.part, active: model.recording,
                level: { _ in model.recording ? Double(model.levels.last ?? 0) : 0 })
                .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Text(amount.advice).font(.headline).contentTransition(.opacity)
                    if amount.enough {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.done)
                            .transition(.scale(scale: 0.2).combined(with: .opacity))
                    }
                    Spacer(minLength: 4)
                    Text("\(Int(amount.seconds)) s").font(.subheadline).monospacedDigit().foregroundStyle(Theme.muted)
                        .contentTransition(.numericText())
                }
                GeometryReader { space in
                    Capsule().fill(Theme.bubble)
                        .overlay(alignment: .leading) {
                            Capsule().fill(amount.enough ? Theme.done : Theme.accent)
                                .frame(width: max(6, space.size.width * amount.part))
                                .opacity(amount.seconds > 0 ? 1 : 0)
                        }
                }
                .frame(height: 6)
            }
        }
        .animation(.linear(duration: 0.1), value: amount.seconds)
        .animation(Theme.move, value: amount.advice)
        #if os(iOS)
        .sensoryFeedback(.success, trigger: amount.enough) { before, now in !before && now && model.recording }
        #endif
        .accessibilityElement(children: .combine)
    }
}

extension Voice {
    /// Not made until its first recording.
    static func new(_ name: String) -> Voice {
        Voice(id: "", name: name, takes: [], cleanSeconds: 0, ready: false, reference: [:])
    }
}
