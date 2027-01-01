import AVFoundation
import Speech

#if os(iOS)
/// iOS needs the app to claim audio before using it. Only recording asks for the microphone.
func activateAudioSession(recording: Bool) throws {
    let session = AVAudioSession.sharedInstance()
    if recording {
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP])
    } else {
        try session.setCategory(.playback)
    }
    try session.setActive(true)
}
#endif

/// Records one take to a WAV file, reporting the input level and the words heard so far.
final class Recorder {
    private var engine = AVAudioEngine()
    private var file: AVAudioFile?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognition: SFSpeechRecognitionTask?
    private var started = Date()
    // The samples are also kept in memory: the file cannot be read while it is still being written.
    private var samples: [Float] = []
    private var rate = 0.0
    private let lock = NSLock()

    static var permission: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .audio) }

    static func requestPermission() async -> Bool {
        let microphone = await AVCaptureDevice.requestAccess(for: .audio)
        await withCheckedContinuation { done in SFSpeechRecognizer.requestAuthorization { _ in done.resume() } }
        return microphone
    }

    var seconds: Double { Date().timeIntervalSince(started) }

    private var url: URL { FileManager.default.temporaryDirectory.appendingPathComponent("vocula-take.wav") }

    /// Returns false when Apple cannot recognise the language on this device (or it is still to be
    /// detected); recording still works. Audio is never sent to a server for recognition.
    func start(language: String, onLevels: @escaping ([Float]) -> Void, onWords: @escaping (String) -> Void) throws -> Bool {
        #if os(iOS)
        try activateAudioSession(recording: true)
        #endif
        engine = AVAudioEngine()  // A fresh engine follows whichever microphone is current.
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { throw EngineError("No microphone was found.") }
        file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
        ], commonFormat: format.commonFormat, interleaved: format.isInterleaved)

        samples = []
        rate = format.sampleRate
        var live = false
        if let recognizer = Language.recognizer(language), SFSpeechRecognizer.authorizationStatus() == .authorized {
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.requiresOnDeviceRecognition = true
            request.shouldReportPartialResults = true
            recognition = recognizer.recognitionTask(with: request) { result, _ in
                guard let text = result?.bestTranscription.formattedString else { return }
                DispatchQueue.main.async { onWords(text) }
            }
            self.request = request
            live = true
        }

        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            try? self?.file?.write(from: buffer)
            self?.request?.append(buffer)
            self?.keep(buffer)
            let levels = Self.levels(buffer)
            DispatchQueue.main.async { onLevels(levels) }
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            _ = stop()
            throw error
        }
        started = Date()
        return live
    }

    private func keep(_ buffer: AVAudioPCMBuffer) {
        guard let data = buffer.floatChannelData?[0] else { return }
        lock.lock()
        samples.append(contentsOf: UnsafeBufferPointer(start: data, count: Int(buffer.frameLength)))
        lock.unlock()
    }

    /// What has been said so far, as a mono WAV.
    func snapshot() -> Data {
        lock.lock()
        let pcm = samples.map { Int16(max(-1, min(1, $0)) * 32767) }
        lock.unlock()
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

    func stop() -> URL? {
        guard file != nil else { return nil }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        request?.endAudio()
        recognition?.finish()
        request = nil
        recognition = nil
        if #available(macOS 15, iOS 18, *) { file?.close() }  // Finish the WAV header before it is read.
        file = nil
        return url
    }

    private static func levels(_ buffer: AVAudioPCMBuffer) -> [Float] {
        guard let data = buffer.floatChannelData?[0] else { return [] }
        let count = Int(buffer.frameLength)
        return stride(from: 0, to: count, by: 1600).map { start in
            let end = min(start + 1600, count)
            var sum: Float = 0
            for index in start..<end { sum += data[index] * data[index] }
            let decibels = 10 * log10(max(sum / Float(end - start), 1e-10))
            return max(0, min(1, (decibels + 55) / 45))
        }
    }
}

/// Plays sentences back to back as they arrive from the engine.
@MainActor
final class Player {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private var session = 0
    private var format: AVAudioFormat?

    init() { engine.attach(node) }

    func stop() {
        session += 1
        node.stop()
    }

    /// Queue a clip; `finished` runs once it has been heard, unless playback was stopped.
    func enqueue(_ clip: AVAudioPCMBuffer, finished: @escaping @MainActor () -> Void) {
        // Takes and generated speech can differ in rate and channels; a mismatch would crash.
        #if os(iOS)
        if AVAudioSession.sharedInstance().category != .playback || !engine.isRunning {
            engine.stop()  // Recording changed the session, so the graph is rebuilt below.
            try? activateAudioSession(recording: false)
        }
        #endif
        if clip.format != format || !engine.isRunning {
            node.stop()
            engine.connect(node, to: engine.mainMixerNode, format: clip.format)
            format = clip.format
            try? engine.start()
        }
        guard engine.isRunning else { return }
        let current = session
        node.scheduleBuffer(clip, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in
                if self?.session == current { finished() }
            }
        }
        node.play()
    }

    static func load(_ url: URL) throws -> AVAudioPCMBuffer {
        let file = try AVAudioFile(forReading: url)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
        else { throw EngineError("Could not read the audio.") }
        try file.read(into: buffer)
        return buffer
    }

    /// Loudest sample in each of `count` equal slices, for drawing.
    static func peaks(_ buffer: AVAudioPCMBuffer, count: Int) -> [Float] {
        guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0, count > 0 else { return [] }
        let size = max(1, Int(buffer.frameLength) / count)
        return (0..<count).map { slice in
            let start = min(slice * size, Int(buffer.frameLength) - 1)
            let end = min(start + size, Int(buffer.frameLength))
            return min(1, (start..<end).reduce(0) { max($0, abs(data[$1])) })
        }
    }
}
