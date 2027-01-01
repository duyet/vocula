// The Blood core against the Swift it stands in for. Run with core/tests/parity.sh.
import Foundation

var failures = 0
func expect(_ same: Bool, _ what: @autoclosure () -> String) {
    if !same {
        failures += 1
        if failures <= 10 { print("FAIL: \(what())") }
    }
}

@main
enum Parity {
    static func main() {
        var random = SystemRandomNumberGenerator()
        var cases = 0
        for length in [0, 1, 2, 3, 1599, 1600, 1601, 4800, 24000, 100_001] {
            for loudness: Float in [0, 0.00001, 0.003, 0.05, 0.5, 1, 1.5] {
                var samples = (0..<length).map { _ in Float.random(in: -loudness...loudness, using: &random) }
                if length > 2 { samples[length / 2] = loudness > 1 ? -2 : loudness }
                for rate in [16000.0, 44100, 48000] {
                    let ours = BloodMeter.wav(samples, rate: rate), theirs = SwiftMeter.wav(samples, rate: rate)
                    expect(ours == theirs, "wav of \(length) samples at \(rate)")
                }
                samples.withUnsafeBufferPointer { samples in
                    let ours = BloodMeter.levels(samples), theirs = SwiftMeter.levels(samples)
                    expect(ours.count == theirs.count && zip(ours, theirs).allSatisfy { abs($0 - $1) < 1e-5 },
                           "levels of \(length) samples at \(loudness)")
                    for count in [1, 7, 48, 200] where length > 0 {
                        let ours = BloodMeter.peaks(samples, count: count)
                        expect(ours == SwiftMeter.peaks(samples, count: count), "\(count) peaks of \(length) samples")
                    }
                }
                cases += 1
            }
        }
        print(failures == 0 ? "ok: \(cases) clips match" : "\(failures) differences")
        exit(failures == 0 ? 0 : 1)
    }
}
