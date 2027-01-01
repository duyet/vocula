import AVFoundation

/// Playful changes made on this device to finished speech. What you hear is what you export.
enum VoiceEffect: String, CaseIterable {
    case normal = "Normal", chipmunk = "Chipmunk", deep = "Deep", cave = "Cave", radio = "Radio"

    /// Seconds to keep rendering after the speech ends, so an echo can die away.
    var tail: Double { self == .cave ? 2 : 0.3 }

    fileprivate func units() -> [AVAudioUnit] {
        switch self {
        case .normal:
            return []
        case .chipmunk, .deep:
            let pitch = AVAudioUnitTimePitch()
            pitch.pitch = self == .chipmunk ? 700 : -450  // In cents; 100 is one semitone.
            return [pitch]
        case .cave:
            let reverb = AVAudioUnitReverb()
            reverb.loadFactoryPreset(.cathedral)
            reverb.wetDryMix = 45
            return [reverb]
        case .radio:
            let band = AVAudioUnitEQ(numberOfBands: 2)
            for (filter, (type, frequency)) in zip(
                band.bands, [(AVAudioUnitEQFilterType.highPass, Float(500)), (.lowPass, 3000)]) {
                (filter.filterType, filter.frequency, filter.bypass) = (type, frequency, false)
            }
            let crackle = AVAudioUnitDistortion()
            crackle.loadFactoryPreset(.speechRadioTower)
            crackle.wetDryMix = 20
            return [band, crackle]
        }
    }
}

enum AudioFormat: String, CaseIterable { case m4a = "M4A", wav = "WAV" }

/// Where rendered copies wait to be played or shared.
let exportFolder = FileManager.default.temporaryDirectory.appendingPathComponent("vocula-export")

/// A file name people can recognise later: the voice, the first words spoken and any effect.
func clipName(voice: String, text: String, effect: VoiceEffect) -> String {
    let words = text.split(whereSeparator: \.isWhitespace).prefix(4).joined(separator: " ")
    let safe = "\(voice) - \(words)".filter { !"/\\:?%*|\"<>".contains($0) }
    let name = String(safe.prefix(60)).trimmingCharacters(in: CharacterSet(charactersIn: " .!?…,"))
    return effect == .normal ? name : "\(name) - \(effect.rawValue)"
}

/// Write `source` as a new file with the effect applied.
func renderClip(_ source: URL, effect: VoiceEffect, format: AudioFormat, name: String) throws -> URL {
    let input = try AVAudioFile(forReading: source)
    let sound = input.processingFormat
    let engine = AVAudioEngine()
    // Offline first, so that building the graph never opens an audio device.
    try engine.enableManualRenderingMode(.offline, format: sound, maximumFrameCount: 4096)
    let player = AVAudioPlayerNode()
    engine.attach(player)
    var last: AVAudioNode = player
    for unit in effect.units() {
        engine.attach(unit)
        engine.connect(last, to: unit, format: sound)
        last = unit
    }
    // The reverb only produces stereo; the mixer folds it back to the source's channels.
    let stereo = AVAudioFormat(standardFormatWithSampleRate: sound.sampleRate, channels: 2)
    engine.connect(last, to: engine.mainMixerNode, format: last is AVAudioUnitReverb ? stereo : sound)
    try engine.start()
    defer { engine.stop() }
    player.scheduleFile(input, at: nil, completionHandler: nil)
    player.play()

    try FileManager.default.createDirectory(at: exportFolder, withIntermediateDirectories: true)
    let output = exportFolder.appendingPathComponent(name).appendingPathExtension(format.rawValue.lowercased())
    try? FileManager.default.removeItem(at: output)
    var settings: [String: Any] = [AVSampleRateKey: sound.sampleRate, AVNumberOfChannelsKey: sound.channelCount]
    switch format {
    case .wav:
        settings[AVFormatIDKey] = kAudioFormatLinearPCM
        settings[AVLinearPCMBitDepthKey] = 16
        settings[AVLinearPCMIsFloatKey] = false
    case .m4a:
        settings[AVFormatIDKey] = kAudioFormatMPEG4AAC
        // The encoder rejects rates too high for the sample rate: 96 kbit/s fits 48 kHz, not 24 kHz.
        settings[AVEncoderBitRateKey] = min(96_000, Int(sound.sampleRate) * 2)
    }
    // Released when this function returns, which finishes the file.
    let file = try AVAudioFile(
        forWriting: output, settings: settings, commonFormat: sound.commonFormat, interleaved: sound.isInterleaved)
    let total = input.length + AVAudioFramePosition(effect.tail * sound.sampleRate)
    guard let buffer = AVAudioPCMBuffer(
        pcmFormat: engine.manualRenderingFormat, frameCapacity: engine.manualRenderingMaximumFrameCount)
    else { throw EngineError("The audio could not be prepared.") }
    while engine.manualRenderingSampleTime < total {
        let count = min(AVAudioFramePosition(buffer.frameCapacity), total - engine.manualRenderingSampleTime)
        guard try engine.renderOffline(AVAudioFrameCount(count), to: buffer) == .success
        else { throw EngineError("The effect could not be applied.") }
        try file.write(from: buffer)
    }
    return output
}
