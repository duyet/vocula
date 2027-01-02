import SwiftUI
import UniformTypeIdentifiers

#if os(macOS)
/// Where audio is added without the recorder: drop files on it, choose them, or start recording.
struct DropArea: View {
    @Bindable var model: AppModel
    let voice: Voice

    var body: some View {
        VStack(spacing: 10) {
            if let status = model.uploading {
                ProgressView().controlSize(.small)
                Text(status).font(Theme.serif(20)).multilineTextAlignment(.center)
            } else {
                Text(model.dropTargeted ? "Drop to add" : "Add audio of one voice")
                    .font(Theme.serif(22)).multilineTextAlignment(.center)
                Text("Drop files here, or record a few lines. WAV, MP3, M4A and more.")
                    .font(.callout).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { buttons }
                    VStack(spacing: 8) { buttons }
                }
                .padding(.vertical, 4)
                HStack(spacing: 4) {
                    Text("Language:").foregroundStyle(Theme.muted)
                    LanguageMenu(languages: model.languages, selected: model.language, offersAuto: true) {
                        model.choose(language: $0)
                    }
                }
                .font(.callout)
                Text("One speaker per file. Only your own voice, or someone who agreed.")
                    .font(.caption).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 250, maxHeight: .infinity)
        .background(Theme.accent.opacity(model.dropTargeted ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(model.dropTargeted ? Theme.accent : Theme.muted.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
        .dropDestination(for: URL.self) { urls, _ in
            Task { await model.addFiles(urls) }
            return !urls.isEmpty
        } isTargeted: {
            model.dropTargeted = $0
        }
    }

    @ViewBuilder private var buttons: some View {
        Button { model.pickingFiles = true } label: { Label("Upload files", systemImage: "square.and.arrow.up") }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button { model.recorderFor = voice.id } label: { Label("Record audio", systemImage: "mic.fill") }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(Theme.accent)
    }
}
#endif

/// A half circle that fills with clean speech, marked where the voice starts to sound close.
struct VoiceMeter: View {
    let seconds: Double
    /// The take being recorded, drawn pale until it has passed the checks.
    let pending: Double
    let minimum: Double
    let best: Double
    let level: Float
    let compact: Bool
    /// Without a Mac nothing checks the takes or learns from them, so only the amount is told.
    var standalone = false

    private var full: Bool { seconds >= best }
    private var amount: String { full ? "Full" : "\(Int(seconds)) s" }
    private var caption: String { full ? "\(Int(seconds)) s recorded" : standalone ? "recorded" : "of clean speech" }

    private var advice: String {
        if standalone {
            return full
                ? "That is as much as a Mac needs to copy a voice."
                : "A Mac copies a voice best from about \(Int(best)) s."
        }
        if full { return "The model uses about \(Int(best)) s, picked from your best takes." }
        if seconds >= minimum { return "Sounds close already. \(Int((best - seconds).rounded(.up))) s more fills the meter." }
        if seconds > 0 { return "Ready to try. \(Int((minimum - seconds).rounded(.up))) s more will sound much closer." }
        return "One clean line is enough to try it."
    }

    var body: some View {
        Group {
            if compact {
                HStack(spacing: 12) {
                    gauge(width: 8).frame(width: 96, height: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(amount).font(Theme.serif(20)).monospacedDigit()
                            Text(caption).font(.caption).foregroundStyle(Theme.muted)
                        }
                        Text(advice).font(.caption)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
            } else {
                VStack(spacing: 8) {
                    ZStack(alignment: .bottom) {
                        orb
                        gauge(width: 12)
                        VStack(spacing: 0) {
                            Text(amount).font(Theme.serif(32)).monospacedDigit().contentTransition(.numericText())
                            Text(caption).font(.caption).foregroundStyle(Theme.muted)
                        }
                        .padding(.bottom, 8)
                    }
                    .frame(width: 200, height: 112)
                    HStack {
                        Text("good from \(Int(minimum)) s")
                        Spacer()
                        Text("best \(Int(best)) s")
                    }
                    .font(.caption).foregroundStyle(Theme.muted)
                    Text(advice).font(.callout).multilineTextAlignment(.center).padding(.top, 4)
                    Text("Best quality: one person, a quiet room, a natural pace.")
                        .font(.caption).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                }
                .padding(14)
                .frame(maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Int(seconds)) seconds \(standalone ? "recorded" : "of clean speech"). \(advice)")
    }

    private var orb: some View {
        Circle()
            .fill(RadialGradient(
                colors: [Theme.accent.opacity(0.08), Theme.accent.opacity(0.34)],
                center: UnitPoint(x: 0.35, y: 0.3), startRadius: 2, endRadius: 70))
            .frame(width: 100, height: 100)
            .blur(radius: 1)
            .scaleEffect(1 + CGFloat(level) * 0.18)
            .animation(.easeOut(duration: 0.12), value: level)
            .offset(y: 8)
    }

    private func gauge(width: CGFloat) -> some View {
        let style = StrokeStyle(lineWidth: width, lineCap: .round)
        let filled = min(1, seconds / best)
        let coming = min(1, (seconds + pending) / best)
        return ZStack {
            Arc(fraction: 1, inset: width).stroke(Theme.muted.opacity(0.4), style: style)
            if pending > 0 { Arc(fraction: coming, inset: width).stroke(Theme.accent.opacity(0.45), style: style) }
            if filled > 0 { Arc(fraction: filled, inset: width).stroke(Theme.accent, style: style) }
            Tick(fraction: minimum / best, inset: width).stroke(Theme.ink, lineWidth: 2)
        }
        .animation(.snappy, value: filled)
        .animation(.linear(duration: 0.1), value: coming)
    }
}

/// The top half of a circle, from the left, as far as `fraction`.
private struct Arc: Shape {
    var fraction: Double
    let inset: CGFloat
    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addArc(
            center: CGPoint(x: rect.midX, y: rect.maxY - inset), radius: min(rect.width / 2, rect.height) - inset,
            startAngle: .degrees(180), endAngle: .degrees(180 + 180 * fraction), clockwise: false)
        return path
    }
}

/// A short line across the arc.
private struct Tick: Shape {
    let fraction: Double
    let inset: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.maxY - inset)
        let radius = min(rect.width / 2, rect.height) - inset
        let angle = Double.pi * (1 + fraction)
        func point(_ distance: CGFloat) -> CGPoint {
            CGPoint(x: center.x + distance * cos(angle), y: center.y + distance * sin(angle))
        }
        var path = Path()
        path.move(to: point(radius - inset * 0.8))
        path.addLine(to: point(radius + inset * 0.8))
        return path
    }
}

/// How many voices there are.
struct VoiceCount: View {
    let count: Int

    var body: some View {
        Text(count == 1 ? "1 voice" : "\(count) voices")
            .font(.caption).foregroundStyle(Theme.muted)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Theme.surface, in: Capsule())
            .overlay(Capsule().stroke(Theme.line))
    }
}
