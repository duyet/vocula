import SwiftUI

/// A finished clip as bars, filled as far as it has been heard. The bars at that point swell with
/// the loudness.
struct ClipWave: View {
    let model: AppModel
    let turn: Turn

    var body: some View {
        TimelineView(.animation(paused: !turn.sounding)) { frame in
            let heard = turn.sounding ? model.heard(of: turn, at: frame.date) : 0
            let level = turn.sounding ? model.player.level(at: frame.date) : 0
            Canvas { context, size in
                guard !turn.peaks.isEmpty else { return }
                let count = max(1, Int(size.width / 5))
                var done = Path(), coming = Path()
                for bar in 0..<count {
                    let x = (Double(bar) + 0.5) * size.width / Double(count)
                    let away = (x - heard * size.width) / 16
                    let peak = Double(turn.peaks[bar * turn.peaks.count / count])
                    let swell = turn.sounding ? 1 + 0.6 * level * exp(-away * away) : 1
                    let part = (0.1 + 0.8 * peak) * swell
                    if x <= heard * size.width { add(x, part, size, to: &done) } else { add(x, part, size, to: &coming) }
                }
                context.stroke(coming, with: .color(Theme.muted.opacity(0.45)), style: barStyle)
                context.stroke(done, with: .color(Theme.accent), style: barStyle)
            }
        }
        .frame(height: 34)
        .accessibilityHidden(true)
    }
}

/// A recording as bars, the loudest of them as high as there is room.
struct TakeWave: View {
    let peaks: [Float]
    let color: Color

    var body: some View {
        Canvas { context, size in
            guard let top = peaks.max(), top > 0 else { return }
            let count = max(1, Int(size.width / 5))
            var path = Path()
            for bar in 0..<count {
                add((Double(bar) + 0.5) * size.width / Double(count), 0.15 + 0.85 * Double(peaks[bar * peaks.count / count] / top), size, to: &path)
            }
            context.stroke(path, with: .color(color), style: barStyle)
        }
    }
}

/// Play or stop, the clip as bars, and its length.
struct ClipPlayer: View {
    let model: AppModel
    let turn: Turn
    #if os(macOS)
    private let button: CGFloat = 38
    #else
    private let button: CGFloat = 44
    #endif

    var body: some View {
        HStack(spacing: 12) {
            Button { turn.sounding ? model.stopPlaying() : model.play(turn) } label: {
                Image(systemName: turn.sounding ? "stop.fill" : "play.fill")
                    .foregroundStyle(Theme.onAccent)
                    .frame(width: button, height: button)
                    .background(Theme.accent, in: Circle())
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(Press())
            .accessibilityLabel(turn.sounding ? "Stop playing" : "Play")
            ClipWave(model: model, turn: turn)
            if let duration = turn.duration {
                Text(model.rendering == turn.id ? "…" : clock(duration))
                    .font(.footnote).monospacedDigit().foregroundStyle(Theme.muted)
            }
        }
        .padding(.leading, 8).padding(.trailing, 18).padding(.vertical, 8)
        .background(Theme.surface, in: Capsule())
        .overlay(Capsule().stroke(Theme.line))
    }
}

/// The voice being recorded, running in from the right.
struct LiveWave: View {
    let model: AppModel
    @StateObject private var belt = Belt()

    /// Levels come three at a time, ten times a second. The belt under them moves evenly.
    private final class Belt: ObservableObject {
        private var place = 0.0
        private var last: Date?

        func move(to date: Date, count: Int) -> Double {
            let passed = min(0.1, last.map { date.timeIntervalSince($0) } ?? 0)
            last = date
            if Double(count) < place { place = 0 }  // A new recording.
            place += (Double(count) - place) * (1 - exp(-passed / 0.09))
            return place
        }
    }

    var body: some View {
        TimelineView(.animation(paused: !model.recording)) { frame in
            let place = belt.move(to: frame.date, count: model.levelCount)
            let levels = model.levels
            let behind = Double(model.levelCount) - place
            Canvas { context, size in
                var path = Path()
                for (index, level) in levels.enumerated() {
                    let x = size.width - 2 + (behind - Double(levels.count - 1 - index)) * 6
                    guard x > 0, x < size.width else { continue }
                    add(x, 0.08 + 0.92 * Double(level), size, to: &path)
                }
                context.stroke(path, with: .linearGradient(
                    Gradient(colors: [Theme.accent.opacity(0.1), Theme.accent]),
                    startPoint: .zero, endPoint: CGPoint(x: size.width * 0.5, y: 0)), style: barStyle)
            }
        }
        .frame(height: 44)
        .accessibilityHidden(true)
    }
}

private let barStyle = StrokeStyle(lineWidth: 3, lineCap: .round)

private func add(_ x: Double, _ part: Double, _ size: CGSize, to path: inout Path) {
    let height = max(0.1, min(1, part) * size.height - 3)
    path.move(to: CGPoint(x: x, y: (size.height - height) / 2))
    path.addLine(to: CGPoint(x: x, y: (size.height + height) / 2))
}

extension AppModel {
    /// How much of a clip has been heard, from 0 to 1.
    func heard(of turn: Turn, at date: Date) -> Double {
        guard let playing = turn.playing else { return 0 }
        let elapsed = player.elapsed(at: date)
        if playing < 0 { return player.seconds.map { elapsed / $0 } ?? 0 }  // One clip, with an effect.
        let lengths = turn.clips.map { Double($0.frameLength) / $0.format.sampleRate }
        let total = lengths.reduce(0, +)
        return total > 0 ? (lengths.prefix(playing).reduce(0, +) + elapsed) / total : 0
    }
}
