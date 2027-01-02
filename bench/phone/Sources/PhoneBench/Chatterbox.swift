import ChatterboxCoreML
import Foundation

/// Chatterbox Nano through the iliasaz port: `VoiceCloner.cloneVoice(from:to:)` once for each speaker,
/// then `generateStream(_:voice:options:)` with the speaker's conditioning file.
func chatterboxNano(modelDirectory: URL, perthDirectory: URL, work: URL) -> Model {
    final class State {
        var model: ChatterboxCoreMLModel?
        var cloner: VoiceCloner?
        var voices: [String: URL] = [:]
    }
    let state = State()
    return Model(
        id: "chatterbox-nano", label: "Chatterbox Nano (iliasaz, Core ML)", repo: "iliasaz/chatterbox-nano-coreml",
        revision: "3fb8f1a29cf456d82268b81c71b9b0fd54658542", licence: "mit",
        runtime: "chatterbox-coreml b8288834, Core ML",
        // SynthRunner.swift:103 (encoder), :161 (cfm), :168 (vocoder); VoiceCloner.swift:43; T3LM and watermark use .all.
        computeUnits: "t3=all encoder=cpuOnly cfm=cpuAndGPU vocoder=cpuAndGPU watermark=all voiceCloner=cpuAndGPU",
        downloadedFolder: modelDirectory,
        load: {
            // A missing watermark would change the audio that is scored, so it stops the run.
            let watermarker = await PerthWatermark.makeOrFallback(localDirectory: perthDirectory)
            guard watermarker is PerthWatermark else { throw PhoneError.message("the Perth watermark did not load") }
            state.model = try await ChatterboxCoreMLModel.load(from: modelDirectory, watermarker: watermarker)
            state.cloner = try await VoiceCloner(modelDirectory: modelDirectory)
        },
        speak: { job, reference in
            guard let model = state.model, let cloner = state.cloner else { throw PhoneError.message("not loaded") }
            var cloneSeconds = 0.0
            if state.voices[job.speaker] == nil {
                let start = Date()
                let conds = work.appendingPathComponent("\(job.speaker)-conds.safetensors")
                try cloner.cloneVoice(from: reference, to: conds)
                state.voices[job.speaker] = conds
                cloneSeconds = Date().timeIntervalSince(start)
            }
            var options = GenerationOptions.default
            options.seed = UInt64(job.seed)
            let start = Date()
            var samples: [Float] = []
            var first: Double?
            for try await chunk in model.generateStream(job.text, voice: state.voices[job.speaker], options: options) {
                if first == nil { first = Date().timeIntervalSince(start) }
                samples += chunk.samples
            }
            return (Spoken(samples: samples, firstAudioSeconds: first), cloneSeconds)
        }
    )
}
