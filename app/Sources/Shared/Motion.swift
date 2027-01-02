import Combine
import Foundation

/// A drop of liquid that stands for a voice. It wobbles in five ways at once, each at the rate that
/// surface tension gives a flat drop, pushed by the loudness of the speech being heard.
final class Drop: ObservableObject {
    static let points = 72
    private static let modes: [Double] = [2, 3, 4, 5, 6]
    private static let rates = modes.map { 3.4 * ($0 * ($0 * $0 - 1) / 6).squareRoot() }
    private static let phases = modes.indices.map { Double($0) * 2.1 }
    /// Every angle's cosine and sine, and those of its multiples, so that a frame needs no more than
    /// ten new ones: cos(na + p) = cos(na)cos(p) - sin(na)sin(p).
    static let circle = (0..<points).map { turn(Double($0)) }
    private static let waves = modes.map { mode in (0..<points).map { turn(mode * Double($0)) } }

    private static func turn(_ steps: Double) -> (cos: Double, sin: Double) {
        let angle = steps / Double(points) * 2 * .pi
        return (cos(angle), sin(angle))
    }

    /// How far each wobble is out, as a part of the radius, and how fast it moves.
    private var out = [Double](repeating: 0, count: modes.count)
    private var speed = [Double](repeating: 0, count: modes.count)
    private(set) var level = 0.0
    private(set) var radius = 1.0
    private var growth = 0.0
    /// From 0, a grey drop, to 1, a voice with its colours.
    private(set) var form: Double?
    /// Runs faster while the voice speaks. The colours turn with it.
    private(set) var time = 0.0
    /// The edge, as the part of the radius it lies outside a circle, at each of `circle`.
    private(set) var edge = [Double](repeating: 0, count: points)
    private var last: Date?

    /// Move on to `date`. A view that was off screen carries on from where it was.
    func advance(to date: Date, level: Double, form target: Double) {
        let passed = last.map { date.timeIntervalSince($0) } ?? 0
        last = date
        step(min(max(passed, 0), 1.0 / 20), level: level)
        let now = form ?? target
        form = now + (target - now) * min(1, passed * 5)
    }

    func step(_ seconds: Double, level heard: Double) {
        guard seconds > 0 else { return }
        time += seconds * (0.55 + heard * 1.5)
        let change = heard - level
        level += change * min(1, seconds * 22)
        let steps = (seconds / 0.006).rounded(.up)
        let h = seconds / steps
        for mode in Self.modes.indices {
            let n = Self.modes[mode], rate = Self.rates[mode], phase = Self.phases[mode]
            let push = change * 3 + heard * sin(time * rate * 1.2 + phase) * 0.5 + 0.05 * sin(time * 0.8 + phase)
            let force = push * rate * rate * 0.085 / ((n - 1) * (n - 1).squareRoot())
            for _ in 0..<Int(steps) {
                speed[mode] += (force - rate * rate * out[mode] - 2 * (0.9 + n * 0.45) * speed[mode]) * h
                out[mode] += speed[mode] * h
            }
            out[mode] = min(0.16, max(-0.16, out[mode]))
        }
        for _ in 0..<Int(steps) {
            growth += (170 * (1 + level * 0.13 - radius) - 13 * growth) * h
            radius += growth * h
        }
        shape()
    }

    /// A tap sets it wobbling.
    func poke() {
        for mode in Self.modes.indices { speed[mode] += (mode % 2 == 0 ? 0.06 : -0.06) * Self.rates[mode] }
        growth += 0.5
    }

    private func shape() {
        for point in edge.indices { edge[point] = 0 }
        for mode in Self.modes.indices {
            let phase = Self.phases[mode] + time * 0.12
            let across = out[mode] * cos(phase), along = out[mode] * sin(phase)
            let wave = Self.waves[mode]
            for point in edge.indices { edge[point] += across * wave[point].cos - along * wave[point].sin }
        }
    }
}

/// Two tuning forks of the same pitch. Strike the first, and the second answers once the sound has
/// reached it, which is what Vocula does with a voice.
final class Forks: ObservableObject {
    /// Slow enough to see.
    static let pitch = 5.0
    private static let turn = 2 * Double.pi * pitch
    private static let rate = 480.0
    /// Samples the sound needs to cross to the second fork.
    private static let delay = 58

    private(set) var struck = 0.0
    private(set) var answer = 0.0
    private var struckSpeed = 0.0
    private var answerSpeed = 0.0
    private var heard = [Double](repeating: 0, count: 64)
    /// How hard the first fork swung over the last four seconds, for the rings that run from it.
    private var swings = [Double](repeating: 0, count: 1024)
    private(set) var count = 0
    private var tick = 64
    private var left = 0.0
    private var last: Date?
    /// True while either fork still moves enough to see. Nothing is drawn again once it is false.
    @Published private(set) var ringing = false

    var swing: Double { hypot(struck, struckSpeed / Self.turn) }
    private var answered: Double { hypot(answer, answerSpeed / Self.turn) }
    /// Seconds since the forks were made, by their own clock.
    var time: Double { Double(count) / 240 }

    func strike() {
        guard swing < 0.5 else { return }  // Struck again and again, the prongs would meet.
        struckSpeed += Self.turn * 0.9
        last = nil
        ringing = true
    }

    /// Keeps the first fork sounding while something is being made.
    func hum() {
        last = nil
        ringing = true
    }

    func advance(to date: Date, humming: Bool) {
        let passed = last.map { date.timeIntervalSince($0) } ?? 0
        last = date
        step(min(max(passed, 0), 1.0 / 20), humming: humming)
        if !humming, ringing, passed > 0, swing < 0.004, answered < 0.004 {
            DispatchQueue.main.async { self.ringing = false }  // Not while the view is being drawn.
        }
    }

    func step(_ seconds: Double, humming: Bool = false) {
        left += seconds
        let h = 1 / Self.rate, turn = Self.turn
        while left >= h {
            left -= h
            let now = Double(count) / 240
            let push = humming ? sin(turn * now) * 0.035 : 0
            let sound = heard[(tick - Self.delay + 64) & 63]
            struckSpeed += (turn * turn * (push - struck) - 2 / 0.9 * struckSpeed) * h
            struck += struckSpeed * h
            answerSpeed += (turn * turn * (0.1 * sound - answer) - 2 / 0.9 * answerSpeed) * h
            answer += answerSpeed * h
            heard[tick & 63] = struck
            tick += 1
            if tick & 1 == 0 {
                swings[count & 1023] = swing
                count += 1
            }
        }
    }

    /// How hard the first fork swung `ago` seconds ago.
    func swing(ago: Double) -> Double {
        let index = count - 1 - Int(ago * 240)
        return index < 0 || ago > 4.2 ? 0 : swings[index & 1023]
    }

    /// How far a prong bends along its length, from its root to its tip: the first way a beam that
    /// is held at one end can swing.
    static let bend: [Double] = (0...7).map { point in
        let s = Double(point) / 7 * 1.8751, g = 0.7341
        return (cosh(s) - cos(s) - g * (sinh(s) - sin(s))) / 2
    }
}
