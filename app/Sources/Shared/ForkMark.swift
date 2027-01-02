import SwiftUI

/// Vocula's mark: a tuning fork, and on either side the prongs of a second one that only move when
/// the first does. It is struck when it appears and when it is tapped.
struct ForkMark: View {
    /// The height of the fork. The view itself takes the room it is given, for the rings.
    let size: CGFloat
    /// The sound running out from the tips.
    var rings = false
    /// Keeps sounding, while something is being made.
    var humming = false

    @StateObject private var forks = Forks()
    @Environment(\.accessibilityReduceMotion) private var still
    @Watched() private var watched

    var body: some View {
        TimelineView(.animation(paused: still || !watched || !(forks.ringing || humming))) { frame in
            let _ = still ? () : forks.advance(to: frame.date, humming: humming)
            Canvas { context, room in
                _ = frame.date
                let place = CGPoint(x: room.width / 2, y: room.height / 2)
                if rings, forks.ringing { drawRings(&context, room, from: CGPoint(x: place.x, y: place.y - size * 0.36)) }
                // The mark is drawn in a square of 1024 whose fork is 652 high.
                context.translateBy(x: place.x, y: place.y)
                context.scaleBy(x: size / 652, y: size / 652)
                context.translateBy(x: -512, y: -514)
                draw(&context)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { forks.strike() }
        .task {
            guard !still else { return }
            try? await Task.sleep(for: .milliseconds(120))
            humming ? forks.hum() : forks.strike()
        }
        .accessibilityHidden(true)
    }

    private func draw(_ context: inout GraphicsContext) {
        let line = StrokeStyle(lineWidth: 88, lineCap: .round, lineJoin: .round)
        let blur = forks.swing
        if blur > 0.02 {
            // The eye sees a fast prong at both ends of its swing.
            for side in [1.0, -1] {
                context.stroke(Self.prongs(side * blur * 30), with: .color(Theme.accent.opacity(0.16 * min(1, blur) + 0.03)), style: line)
            }
        }
        context.stroke(Self.prongs(forks.struck * 30), with: .color(Theme.accent), style: line)
        context.stroke(Self.stem, with: .color(Theme.accent), style: line)
        for side in [-1.0, 1] {
            context.stroke(Self.bar(512 + side * (250 + forks.answer * 34)), with: .color(Theme.accent), style: StrokeStyle(lineWidth: 60, lineCap: .round))
        }
    }

    /// The U of the fork with its tips `out` apart from where they rest.
    static func prongs(_ out: Double) -> Path {
        func y(_ step: Int) -> Double { 452 - Double(step) / 7 * 220 }
        return Path { path in
            path.move(to: CGPoint(x: 402 - out * Forks.bend[7], y: y(7)))
            for step in (0..<7).reversed() { path.addLine(to: CGPoint(x: 402 - out * Forks.bend[step], y: y(step))) }
            path.addArc(tangent1End: CGPoint(x: 402, y: 562), tangent2End: CGPoint(x: 512, y: 562), radius: 110)
            path.addArc(tangent1End: CGPoint(x: 622, y: 562), tangent2End: CGPoint(x: 622, y: 452), radius: 110)
            for step in 1...7 { path.addLine(to: CGPoint(x: 622 + out * Forks.bend[step], y: y(step))) }
        }
    }

    static let stem = Path { path in
        path.move(to: CGPoint(x: 512, y: 562))
        path.addLine(to: CGPoint(x: 512, y: 796))
    }

    /// A prong of the second fork.
    static func bar(_ x: Double) -> Path {
        Path { path in
            path.move(to: CGPoint(x: x, y: 290))
            path.addLine(to: CGPoint(x: x, y: 400))
        }
    }

    /// Each ring left the tips when the prongs were furthest apart, and is as strong as they swung then.
    private func drawRings(_ context: inout GraphicsContext, _ room: CGSize, from tips: CGPoint) {
        let speed = 210.0, apart = speed / Forks.pitch
        let reach = hypot(room.width, room.height)
        var radius = (forks.time * speed).truncatingRemainder(dividingBy: apart)
        while radius < reach {
            let strength = forks.swing(ago: radius / speed)
            if strength > 0.012 {
                let fade = 0.5 * strength / (1 + radius / 70).squareRoot() * min(1, radius / (size * 0.4))
                let ring = CGRect(x: tips.x - radius, y: tips.y - radius, width: radius * 2, height: radius * 2)
                context.stroke(Path(ellipseIn: ring), with: .color(Theme.accent.opacity(fade)), lineWidth: 2)
            }
            radius += apart
        }
    }
}
