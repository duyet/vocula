import Foundation

#if canImport(CVoculaCore)
import CVoculaCore
#endif

/// The sums behind the level bars, a clip's waveform and the take sent while still recording. The
/// Mac app built by build.sh runs them in the Blood core (core/meter.blood); the Xcode builds,
/// which do not link it, run the Swift below. core/tests/parity.swift holds the two together.
enum Meter {
    /// Samples behind each level bar.
    static let window = 1600

    /// A level from 0 to 1 for each window of samples.
    static func levels(_ samples: UnsafeBufferPointer<Float>) -> [Float] {
        #if canImport(CVoculaCore)
        BloodMeter.levels(samples)
        #else
        SwiftMeter.levels(samples)
        #endif
    }

    /// The loudest sample in each of `count` equal slices.
    static func peaks(_ samples: UnsafeBufferPointer<Float>, count: Int) -> [Float] {
        guard !samples.isEmpty, count > 0 else { return [] }
        #if canImport(CVoculaCore)
        return BloodMeter.peaks(samples, count: count)
        #else
        return SwiftMeter.peaks(samples, count: count)
        #endif
    }

    /// A mono 16 bit WAV file of the samples.
    static func wav(_ samples: [Float], rate: Double) -> Data {
        #if canImport(CVoculaCore)
        BloodMeter.wav(samples, rate: rate)
        #else
        SwiftMeter.wav(samples, rate: rate)
        #endif
    }
}

#if canImport(CVoculaCore)
enum BloodMeter {
    /// A trap inside Blood ends the call with a zero result, not the app, so it is asked for.
    private static func check() {
        precondition(blood_last_trap_code() == 0, String(cString: blood_last_trap_msg()))
    }

    static func levels(_ samples: UnsafeBufferPointer<Float>) -> [Float] {
        let count = (samples.count + Meter.window - 1) / Meter.window
        return [Float](unsafeUninitializedCapacity: count) { out, written in
            written = Int(vc_levels(samples.baseAddress, samples.count, UInt64(Meter.window), out.baseAddress, count))
            check()
        }
    }

    static func peaks(_ samples: UnsafeBufferPointer<Float>, count: Int) -> [Float] {
        var out = [Float](repeating: 0, count: count)
        out.withUnsafeMutableBufferPointer { vc_peaks(samples.baseAddress, samples.count, $0.baseAddress, $0.count) }
        check()
        return out
    }

    static func wav(_ samples: [Float], rate: Double) -> Data {
        var wav = Data(count: 44 + samples.count * 2)
        let length = samples.withUnsafeBufferPointer { samples in
            wav.withUnsafeMutableBytes { out in
                vc_wav(
                    samples.baseAddress, samples.count, UInt32(rate),
                    out.baseAddress?.assumingMemoryBound(to: UInt8.self), out.count)
            }
        }
        check()
        precondition(length == wav.count, "The recording is too long for a WAV file.")
        return wav
    }
}
#endif

enum SwiftMeter {
    static func levels(_ samples: UnsafeBufferPointer<Float>) -> [Float] {
        stride(from: 0, to: samples.count, by: Meter.window).map { start in
            let end = min(start + Meter.window, samples.count)
            var sum: Float = 0
            for index in start..<end { sum += samples[index] * samples[index] }
            let decibels = 10 * log10(max(sum / Float(end - start), 1e-10))
            return max(0, min(1, (decibels + 55) / 45))
        }
    }

    static func peaks(_ samples: UnsafeBufferPointer<Float>, count: Int) -> [Float] {
        let size = max(1, samples.count / count)
        return (0..<count).map { slice in
            let start = min(slice * size, samples.count - 1)
            let end = min(start + size, samples.count)
            return min(1, (start..<end).reduce(0) { max($0, abs(samples[$1])) })
        }
    }

    static func wav(_ samples: [Float], rate: Double) -> Data {
        let pcm = samples.map { Int16(max(-1, min(1, $0)) * 32767) }
        var wav = Data()
        func text(_ value: String) { wav.append(contentsOf: value.utf8) }
        func number<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) }
        }
        text("RIFF"); number(UInt32(36 + pcm.count * 2)); text("WAVE")
        text("fmt "); number(UInt32(16)); number(UInt16(1)); number(UInt16(1))
        number(UInt32(rate)); number(UInt32(rate) * 2); number(UInt16(2)); number(UInt16(16))
        text("data"); number(UInt32(pcm.count * 2))
        pcm.withUnsafeBytes { wav.append(contentsOf: $0) }
        return wav
    }
}
