import Accelerate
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

    #if DEBUG
    /// Stands in for a microphone and a reader in the UI tests: the words "heard", over a tone.
    private static let rehearsed = UserDefaults.standard.string(forKey: "microphone")
    private var rehearsal: Timer?

    private func rehearse(_ text: String, onLevels: @escaping ([Float]) -> Void, onWords: @escaping (String) -> Void) {
        let words = text.split(separator: " ")
        var said = 0
        samples = []
        rate = 24000
        started = Date()
        rehearsal = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self else { return }
            said += 1
            samples += (0..<2400).map { sin(Float($0) * 0.0576) * (said > words.count ? 0 : 0.3) }
            onLevels([said > words.count ? 0 : 0.7])
            if said <= words.count { onWords(words[..<said].joined(separator: " ")) }
        }
    }
    #endif

    static var permission: AVAuthorizationStatus {
        #if DEBUG
        if rehearsed != nil { return .authorized }
        #endif
        return microphone
    }
    private static var microphone: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .audio) }
    static var recognitionRefused: Bool { [.denied, .restricted].contains(SFSpeechRecognizer.authorizationStatus()) }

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
        #if DEBUG
        if let text = Self.rehearsed {
            rehearse(text, onLevels: onLevels, onWords: onWords)
            return true
        }
        #endif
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
        return wavData(pcm, rate: rate)
    }

    func stop() -> URL? {
        #if DEBUG
        rehearsal?.invalidate()
        #endif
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

/// The length of a clip and how loud each moment of it is, so that what moves on screen can follow
/// what is heard without listening to the output.
struct Sound {
    private static let rate = 60.0
    let seconds: Double
    private let levels: [Float]

    init(_ clip: AVAudioPCMBuffer) {
        seconds = Double(clip.frameLength) / clip.format.sampleRate
        guard let data = clip.floatChannelData?[0] else {
            levels = []
            return
        }
        let size = max(1, Int(clip.format.sampleRate / Self.rate))
        levels = stride(from: 0, to: Int(clip.frameLength), by: size).map { start in
            var power: Float = 0
            vDSP_rmsqv(data + start, 1, &power, vDSP_Length(min(size, Int(clip.frameLength) - start)))
            // Speech at a normal level sits near -20 dB.
            return max(0, min(1, (20 * log10(max(power, 1e-5)) + 50) / 40))
        }
    }

    func level(at elapsed: Double) -> Double {
        let place = elapsed * Self.rate
        guard place >= 0, place < Double(levels.count) else { return 0 }
        let index = Int(place), next = min(index + 1, levels.count - 1)
        return Double(levels[index]) + Double(levels[next] - levels[index]) * (place - Double(index))
    }
}

/// Plays sentences back to back as they arrive from the engine.
@MainActor
final class Player {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private var session = 0
    private var format: AVAudioFormat?
    /// The clips waiting to be heard, the first of which is being heard now.
    private var sounds: [Sound] = []
    /// When the clip being heard started, as it reaches the listener.
    private(set) var began: Date?

    init() { engine.attach(node) }

    func stop() {
        session += 1
        node.stop()
        sounds = []
        began = nil
    }

    /// Seconds of the current clip heard by `date`.
    func elapsed(at date: Date) -> Double {
        began.map { max(0, min(date.timeIntervalSince($0), sounds.first?.seconds ?? 0)) } ?? 0
    }

    /// The length of the current clip.
    var seconds: Double? { sounds.first?.seconds }

    /// How loud the speech is at `date`, from 0 to 1.
    func level(at date: Date) -> Double {
        guard let began, let sound = sounds.first else { return 0 }
        return sound.level(at: date.timeIntervalSince(began))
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
        if sounds.isEmpty { began = Date().addingTimeInterval(engine.outputNode.presentationLatency) }
        sounds.append(Sound(clip))
        let current = session
        node.scheduleBuffer(clip, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.session == current else { return }
                self.sounds.removeFirst()
                self.began = self.sounds.isEmpty ? nil : Date()
                finished()
            }
        }
        node.play()
    }

    nonisolated static func load(_ url: URL) throws -> AVAudioPCMBuffer {
        let file = try AVAudioFile(forReading: url)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
        else { throw EngineError("Could not read the audio.") }
        try file.read(into: buffer)
        return buffer
    }

    /// Loudest sample in each of `count` equal slices, for drawing.
    nonisolated static func peaks(_ buffer: AVAudioPCMBuffer, count: Int) -> [Float] {
        guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0, count > 0 else { return [] }
        let size = max(1, Int(buffer.frameLength) / count)
        return (0..<count).map { slice in
            let start = min(slice * size, Int(buffer.frameLength) - 1)
            let end = min(start + size, Int(buffer.frameLength))
            return min(1, (start..<end).reduce(0) { max($0, abs(data[$1])) })
        }
    }
}

extension AVAudioPCMBuffer {
    /// Brings speech to the same loudness as any other, for a fair comparison: the louder of two clips
    /// always seems the better one. Pauses do not count, and nothing gets louder than fits.
    func even(at decibels: Float = -24) {
        guard let data = floatChannelData, frameLength > 0 else { return }
        let count = Int(frameLength), size = max(1, Int(format.sampleRate / 20))
        let powers = stride(from: 0, to: count, by: size).map { start -> Float in
            var power: Float = 0
            vDSP_measqv(data[0] + start, 1, &power, vDSP_Length(min(size, count - start)))
            return power
        }
        let quiet = powers.reduce(0, +) / Float(powers.count) / 10
        let speech = powers.filter { $0 > quiet }
        guard !speech.isEmpty else { return }
        var peak: Float = 0
        vDSP_maxmgv(data[0], 1, &peak, vDSP_Length(count))
        var gain = min((pow(10, decibels / 10) * Float(speech.count) / speech.reduce(0, +)).squareRoot(), 1 / peak)
        for channel in 0..<Int(format.channelCount) {
            vDSP_vsmul(data[channel], 1, &gain, data[channel], 1, vDSP_Length(count))
        }
    }
}
