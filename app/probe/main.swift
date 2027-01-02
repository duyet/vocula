import AVFoundation

final class Probe: NSObject, AVSpeechSynthesizerDelegate {
    let synthesizer = AVSpeechSynthesizer()
    var frames = 0, buffers = 0, rate = 0.0, done = false
    var lines: [String] = []
    func log(_ text: String) { lines.append(text) }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, willSpeakRangeOfSpeechString r: NSRange, utterance: AVSpeechUtterance) {
        log("will \(r.location)+\(r.length) at buffer \(buffers) = \(Double(frames) / max(rate, 1)) s")
    }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, willSpeak marker: AVSpeechSynthesisMarker, utterance: AVSpeechUtterance) {
        log("marker-delegate \(marker.mark.rawValue) \(marker.textRange) byte \(marker.byteSampleOffset) at buffer \(buffers)")
    }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { log("didFinish at buffer \(buffers)") }

    func run(_ voice: AVSpeechSynthesisVoice?, delegate: Bool, markers: Bool) {
        frames = 0; buffers = 0; done = false; lines = []
        synthesizer.delegate = delegate ? self : nil
        let utterance = AVSpeechUtterance(string: "The quiet river runs past nine old houses before it reaches the sea.")
        utterance.voice = voice
        let take: (AVAudioBuffer) -> Void = { buffer in
            guard let buffer = buffer as? AVAudioPCMBuffer else { return }
            self.rate = buffer.format.sampleRate
            if buffer.frameLength == 0 { self.done = true; self.log("empty buffer") } else {
                self.buffers += 1
                self.frames += Int(buffer.frameLength)
            }
        }
        if markers {
            synthesizer.write(utterance, toBufferCallback: take) { found in
                self.log("markers \(found.map { "\($0.mark.rawValue):\($0.textRange.location)+\($0.textRange.length)@\($0.byteSampleOffset)" }) at buffer \(self.buffers) frames \(self.frames)")
            }
        } else {
            synthesizer.write(utterance, toBufferCallback: take)
        }
        let end = Date().addingTimeInterval(15)
        while !done, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.7))
        print("PROBE == \(voice?.identifier ?? "default") quality \(voice?.quality.rawValue ?? 0) delegate \(delegate) markers \(markers): \(buffers) buffers, \(frames) frames, \(rate) Hz")
        for line in lines.prefix(40) { print("PROBE   \(line)") }
    }
}

setvbuf(stdout, nil, _IONBF, 0)
let english = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en-US") }
print("PROBE voices:", english.map(\.identifier))
let probe = Probe()
probe.run(AVSpeechSynthesisVoice(language: "en-US"), delegate: true, markers: true)
probe.run(AVSpeechSynthesisVoice(language: "en-US"), delegate: true, markers: false)
if let other = english.first(where: { $0.identifier != AVSpeechSynthesisVoice(language: "en-US")?.identifier }) {
    probe.run(other, delegate: true, markers: true)
}
