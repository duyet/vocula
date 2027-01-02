import SwiftUI

/// The colours of a voice: a body, and five lights that wander through it.
struct Palette {
    let body: Color
    let lights: [Gradient]

    private init(_ body: Int, _ lights: [Int]) {
        self.body = Self.color(body)
        self.lights = lights.map { light in
            let color = Self.color(light)
            return Gradient(stops: [
                .init(color: color.opacity(0.95), location: 0), .init(color: color.opacity(0.43), location: 0.55),
                .init(color: color.opacity(0), location: 1),
            ])
        }
    }

    private static func color(_ hex: Int) -> Color {
        Color(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    private static let all = [
        Palette(0x1F74F2, [0xD9EFFF, 0x0A2F8F, 0xFFB79A, 0x6CBEFF, 0x145CE8]),
        Palette(0x2F9A86, [0xE4F7D8, 0x0C4A52, 0xF2CF7A, 0x82D6BE, 0x187670]),
        Palette(0xF08B4A, [0xFFF0CF, 0xB23A4E, 0xFFD0C0, 0xFFBE6E, 0xE06242]),
    ]

    /// Each voice in a list has its own, as far as they go.
    static func of(_ index: Int) -> Palette { all[index % all.count] }
}

extension AppModel {
    func palette(of voice: Voice?) -> Palette {
        guard let voice, voice.id != Voice.builtIn.id else { return .of(0) }
        // A voice that is still being made gets the next colours. The built-in voice has the first.
        return .of((voices.firstIndex { $0.id == voice.id } ?? voices.count) + (standalone ? 1 : 0))
    }
}

/// A voice as a living drop: it drifts while quiet, and moves with what is heard.
struct VoiceOrb: View {
    let palette: Palette
    /// From 0, a grey drop, to 1, a voice with enough to go on.
    var form = 1.0
    /// Drawn at the screen's full rate while this is true, and at 30 frames a second otherwise.
    var active = false
    var level: (Date) -> Double = { _ in 0 }

    @StateObject private var drop = Drop()
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TimelineView(.animation(minimumInterval: active ? nil : 1.0 / 30, paused: still || phase != .active)) { frame in
            let _ = drop.advance(to: frame.date, level: still ? 0 : level(frame.date), form: form)
            Canvas { context, size in
                _ = frame.date  // A new date is a new drawing.
                draw(&context, size)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .contentShape(Circle())
        .onTapGesture { drop.poke() }
        .accessibilityHidden(true)
    }

    private func draw(_ context: inout GraphicsContext, _ size: CGSize) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let side = min(size.width, size.height)
        let radius = side * 0.355 * min(1.24, max(0.6, drop.radius))
        let form = still ? self.form : drop.form ?? self.form

        // Two pale shells swell out of it with the loudness.
        if drop.level > 0.02 {
            for shell in [2.0, 1.0] {
                let wide = min(side * 0.49, radius * (1 + 0.13 * shell * drop.level))
                context.fill(
                    outline(center, wide, stretch: 1 + shell * 0.7),
                    with: .color(palette.body.opacity(0.18 * drop.level / shell * form)))
            }
        }

        let body = outline(center, radius)
        var inside = context
        inside.clip(to: body)
        let all = Path(CGRect(origin: .zero, size: size))
        inside.fill(all, with: .color(palette.body))
        for (index, light) in palette.lights.enumerated() {
            let i = Double(index)
            let angle = drop.time * (0.5 + 0.13 * i) * (index % 2 == 0 ? 1 : -1) + i * 2 * .pi / 5
            let away = radius * (0.52 + 0.2 * sin(drop.time * 0.7 + i * 2) + drop.level * 0.12)
            inside.fill(all, with: .radialGradient(
                light, center: CGPoint(x: center.x + away * cos(angle), y: center.y + away * sin(angle)),
                startRadius: 0, endRadius: radius * (0.95 + 0.18 * sin(drop.time * 0.5 + i))))
        }
        if form < 1 { inside.fill(all, with: .color(Theme.orbGrey.opacity(1 - form))) }
        inside.fill(all, with: .radialGradient(
            Self.shine, center: CGPoint(x: center.x - radius * 0.34, y: center.y - radius * 0.46),
            startRadius: 0, endRadius: radius * 0.8))
        let rim = max(1, side * 0.014)
        inside.stroke(outline(center, radius - rim * 0.4), with: .color(.white.opacity(0.34)), lineWidth: rim)
    }

    private static let shine = Gradient(stops: [
        .init(color: .white.opacity(0.5), location: 0), .init(color: .white.opacity(0.22), location: 0.55),
        .init(color: .white.opacity(0), location: 1),
    ])

    /// The drop's edge as one smooth curve.
    private func outline(_ center: CGPoint, _ radius: CGFloat, stretch: Double = 1) -> Path {
        func point(_ index: Int) -> CGPoint {
            let place = index % Drop.points
            let reach = radius * (1 + drop.edge[place] * stretch)
            return CGPoint(x: center.x + reach * Drop.circle[place].cos, y: center.y + reach * Drop.circle[place].sin)
        }
        return Path { path in
            var last = point(0)
            for index in 1...(Drop.points + 1) {
                let next = point(index)
                let middle = CGPoint(x: (last.x + next.x) / 2, y: (last.y + next.y) / 2)
                if index == 1 { path.move(to: middle) } else { path.addQuadCurve(to: middle, control: last) }
                last = next
            }
            path.closeSubpath()
        }
    }
}

/// A voice in a list, too small to move.
struct VoiceDot: View {
    let palette: Palette
    var size = 30.0

    var body: some View {
        ZStack {
            Circle().fill(palette.body)
            light(1, UnitPoint(x: 0.76, y: 0.7))
            light(2, UnitPoint(x: 0.24, y: 0.82))
            light(0, UnitPoint(x: 0.32, y: 0.26))
        }
        .clipShape(Circle())
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func light(_ index: Int, _ place: UnitPoint) -> some View {
        Circle().fill(RadialGradient(
            gradient: palette.lights[index], center: place, startRadius: 0, endRadius: size * 0.55))
    }
}
