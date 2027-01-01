import AVFoundation

/// The longest audio the engine takes in one upload.
private let uploadMaxSeconds = 300.0
private let uploadRate = 24000.0

/// An audio file of any kind the system reads, as the mono 24 kHz WAV the engine takes.
/// `cut` says the file was longer than one upload may be, and only its start was used.
func uploadWAV(_ url: URL) throws -> (wav: Data, cut: Bool) {
    // A sandboxed app, and an iPhone, may only read a picked file between these two calls.
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }

    let file = try AVAudioFile(forReading: url)
    guard let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: uploadRate, channels: 1, interleaved: true),
          let converter = AVAudioConverter(from: file.processingFormat, to: target),
          let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 16384),
          let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: 16384)
    else { throw EngineError("Could not read the audio.") }
    converter.downmix = true  // Otherwise a stereo file keeps only its left side.

    let limit = Int(uploadMaxSeconds * uploadRate)
    var pcm: [Int16] = []
    var failure: Error?
    var status = AVAudioConverterOutputStatus.haveData
    while status != .endOfStream, pcm.count < limit {
        var error: NSError?
        status = converter.convert(to: output, error: &error) { _, state in
            if file.framePosition < file.length {
                do { try file.read(into: input) } catch { failure = error }
                if failure == nil, input.frameLength > 0 {
                    state.pointee = .haveData
                    return input
                }
            }
            state.pointee = .endOfStream
            return nil
        }
        if let problem = failure ?? error { throw problem }
        guard status != .error, let samples = output.int16ChannelData?[0] else { throw EngineError("Could not read the audio.") }
        pcm.append(contentsOf: UnsafeBufferPointer(start: samples, count: Int(output.frameLength)))
    }
    guard !pcm.isEmpty else { throw EngineError("That file has no audio.") }
    let cut = Double(file.length) / file.processingFormat.sampleRate > uploadMaxSeconds
    return (wavData(Array(pcm.prefix(limit)), rate: uploadRate), cut)
}

/// 16-bit mono samples as a WAV file.
func wavData(_ pcm: [Int16], rate: Double) -> Data {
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
