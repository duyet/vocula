import Foundation

/// One line of `jobs.json`, as `bench/run.py --export jobs` writes it.
struct Job: Decodable {
    let speaker: String
    let language: String
    let reference: String
    let textId: String
    let text: String
    let seed: Int
    let file: String

    enum CodingKeys: String, CodingKey {
        case speaker, language, reference, text, seed, file
        case textId = "text_id"
    }
}

/// One made clip, or the reason it was not made.
struct Clip: Encodable {
    let speaker: String
    let textId: String
    let seed: Int
    var computeSeconds: Double?
    var firstAudioSeconds: Double?
    var cloneSeconds: Double?
    var peakProcessGb: Double?
    var error: String?

    enum CodingKeys: String, CodingKey {
        case speaker, seed, error
        case textId = "text_id"
        case computeSeconds = "compute_seconds"
        case firstAudioSeconds = "first_audio_seconds"
        case cloneSeconds = "clone_seconds"
        case peakProcessGb = "peak_process_gb"
    }
}

/// What a model gives back for one sentence: 24 kHz mono samples, and when the first ones were ready.
struct Spoken {
    let samples: [Float]
    let firstAudioSeconds: Double?
}

/// A model under test. `speak` clones the job's voice on first use, and that time is part of the first clip.
struct Model {
    let id: String
    let label: String
    let repo: String
    let revision: String
    let licence: String
    let runtime: String
    let computeUnits: String
    let downloadedFolder: URL
    let load: () async throws -> Void
    /// Returns the clone time too, 0 when the voice was already cloned.
    let speak: (Job, URL) async throws -> (spoken: Spoken, cloneSeconds: Double)
}
