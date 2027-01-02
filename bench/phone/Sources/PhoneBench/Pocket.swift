import FluidAudio
import Foundation

/// Pocket TTS through FluidAudio: `cloneVoice(from:)` once for each speaker, then `synthesize(text:voiceData:)`.
/// FluidAudio's public calls take no seed, so the job's seed is not used and each clip is an unseeded draw.
func pocketTts(cache: URL) -> Model {
    final class State {
        var manager: PocketTtsManager
        var voices: [String: PocketTtsVoiceData] = [:]
        init(cache: URL) { manager = PocketTtsManager(directory: cache) }
    }
    let state = State(cache: cache)
    let repo = "FluidInference/pocket-tts-coreml"
    let revision = "c2e998e269e4d4b51f74061faddb8450cd8f9a9a"
    return Model(
        id: "pocket-tts", label: "Pocket TTS 100M (FluidAudio, Core ML)", repo: repo, revision: revision,
        licence: "cc-by-4.0",
        runtime: "FluidAudio 0.9.1, Core ML",
        // PocketTtsComputeUnits.swift:70-77 and :82, placement .gpu, precision .fp16.
        computeUnits: "conditioner=all flowLM=all flowDecoder=all mimiDecoder=cpuOnly mimiEncoder=cpuAndGPU",
        downloadedFolder: cache,
        load: {
            // Downloads come from this commit, not from main (ModelRegistry.swift:77, used by ModelHub.swift:173).
            ModelRegistry.revisionOverrides = [repo: revision]
            try await state.manager.initialize()
        },
        speak: { job, reference in
            var cloneSeconds = 0.0
            if state.voices[job.speaker] == nil {
                let start = Date()
                state.voices[job.speaker] = try await state.manager.cloneVoice(from: reference)
                cloneSeconds = Date().timeIntervalSince(start)
            }
            let wav = try await state.manager.synthesize(text: job.text, voiceData: state.voices[job.speaker]!)
            return (Spoken(samples: try samples(ofWav: wav), firstAudioSeconds: nil), cloneSeconds)
        }
    )
}

/// The samples of a 16-bit mono WAV, which is what `synthesize` returns (PocketTtsSynthesizer+Types.swift:8).
func samples(ofWav wav: Data) throws -> [Float] {
    let bytes = [UInt8](wav)
    var at = 12
    while at + 8 <= bytes.count {
        let size = Int(bytes[at + 4]) | Int(bytes[at + 5]) << 8 | Int(bytes[at + 6]) << 16 | Int(bytes[at + 7]) << 24
        if bytes[at..<at + 4].elementsEqual("data".utf8) {
            let end = min(bytes.count, at + 8 + size)
            return stride(from: at + 8, to: end - 1, by: 2).map {
                Float(Int16(bitPattern: UInt16(bytes[$0]) | UInt16(bytes[$0 + 1]) << 8)) / 32768
            }
        }
        at += 8 + size + size % 2
    }
    throw PhoneError.message("the WAV from Pocket TTS has no data chunk")
}
