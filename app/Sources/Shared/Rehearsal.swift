#if DEBUG
import AVFoundation

// Made-up data for pictures of the app: see screenshots.sh and screenshots-mac.sh.

extension Build {
    init(
        _ id: String, _ label: String, _ name: String, gb: Double, done: Double = 0, state: String = "missing",
        installed: Bool = false, newest: Bool? = nil, standard: Bool = false, error: String? = nil, lack: Lack? = nil,
        memory: Double? = nil, pace: Double? = nil, words: Bool = false, measured: [Finding] = []
    ) {
        self.init(
            id: id, label: label, name: name, default: standard, bytes: gb * 1e9, state: installed ? "ready" : state,
            installed: installed, newest: newest ?? installed, left: gb * 1e9, done: done * 1e9, error: error, lack: lack,
            pace: pace, memoryGb: Memory(mac: memory), words: words, measured: measured)
    }
}

extension Catalogue {
    /// Three models in the words of the registry, of which the first ones are `here`, and perhaps the last is coming.
    static func usual(here: Int, coming: Bool = false) -> Catalogue {
        func finding(_ metric: String, value: Double? = nil, from: Double? = nil, to: Double? = nil) -> Build.Finding {
            .init(
                metric: metric, method: "likeness-1", language: "en", value: value, from: from, to: to, speakers: 4, clips: 8,
                device: "Apple M2, 16 GB", date: "2027-01-02")
        }
        func row(_ model: String, _ kind: String, _ name: String, _ gb: Double, listens: Bool = false) -> Stored {
            Stored(
                model: model, kind: kind, name: name, listens: listens, bytes: gb * 1e9, frees: gb * 1e9, shared: false,
                used: Date().timeIntervalSince1970 - 6 * 86400)
        }
        return Catalogue(
            free: 41e9, methods: ["likeness-1": Method(samePerson: [0.65, 0.86], otherPeople: [0.06, 0.15])],
            models: [
                Listing(
                    id: "voxcpm2", name: "VoxCPM2", maker: "OpenBMB", released: "2026-04-03",
                    summary: "Speaks 30 languages, and can follow a style.",
                    goodFor: ["30 languages", "Styles, such as calm or whispering"],
                    notGoodFor: [
                        "Macs with less than 16 GB of memory", "Live conversation: on an M2 it is slower than speech",
                        "Sounding most like you while a style is on",
                    ],
                    languages: Language.regions.keys + ["km", "lo", "my", "sw", "tl"], licence: .init(id: "Apache-2.0", commercial: "yes"),
                    popularity: .init(downloads: 1_608_479, seen: "2027-01-02"),
                    reported: [
                        .init(metric: "likeness", language: "en", value: 72.7, by: "Open TTS Leaderboard", who: "others"),
                        .init(metric: "word_errors", language: "en", value: 2.65, by: "Open TTS Leaderboard", who: "others"),
                    ],
                    builds: [
                        Build(
                            "voxcpm2-8bit", "8-bit", "VoxCPM2 8-bit", gb: 3.2, installed: here > 0, standard: true, memory: 16,
                            pace: here > 0 ? 1.7 : nil,
                            measured: [
                                finding("likeness", value: 0.76), finding("word_errors", value: 0),
                                finding("speed", from: 1.5, to: 2),
                            ]),
                        Build("voxcpm2-4bit", "4-bit", "VoxCPM2 4-bit", gb: 2.3),
                        Build("voxcpm2-bf16", "Full", "VoxCPM2 Full", gb: 5),
                    ]),
                Listing(
                    id: "qwen3-tts", name: "Qwen3-TTS 0.6B", maker: "Qwen", released: "2026-01-21",
                    summary: "Ten languages.",
                    goodFor: ["English and nine other languages"], notGoodFor: ["Styles: it takes none while it copies a voice"],
                    languages: ["de", "en", "es", "fr", "it", "ja", "ko", "pt", "ru", "zh"],
                    licence: .init(id: "Apache-2.0", commercial: "yes"),
                    popularity: .init(downloads: 1_140_273, seen: "2027-01-02"),
                    builds: [Build("qwen3-tts", "Full", "Qwen3-TTS 0.6B", gb: 2.5, installed: here > 1, words: true)]),
                Listing(
                    id: "chatterbox", name: "Chatterbox", maker: "Resemble AI", released: "2025-04-24",
                    summary: "English only. Copies a voice from sound alone, without the words.",
                    goodFor: ["English", "Recordings without words"],
                    notGoodFor: ["Any other language", "Styles: Vocula cannot pass it one yet"],
                    languages: ["en"], licence: .init(id: "MIT", commercial: "yes"),
                    popularity: .init(downloads: 4_673_918, seen: "2027-01-02"),
                    builds: [Build(
                        "chatterbox", "Full", "Chatterbox", gb: 3.2, done: coming ? 1.2 : 0, state: coming ? "downloading" : "missing",
                        installed: here > 2)]),
            ],
            downloads: here == 0 ? [] : [
                row("voxcpm2-8bit", "model", "VoxCPM2 8-bit", 3.2), row("qwen3-tts", "model", "Qwen3-TTS 0.6B", 2.5),
                row("whisper-large-v3-turbo", "model", "Speech model", 1.6, listens: true),
                row("chatterbox", "unfinished", "Chatterbox", 0.4),
            ])
    }

    /// One row for each state a model can be in.
    static var everyState: Catalogue {
        func example(_ id: String, _ build: Build, commercial: String = "yes", withdrawn: String? = nil) -> Listing {
            Listing(
                id: id, name: "Example model", maker: "", released: "", summary: "", goodFor: [], notGoodFor: [],
                languages: ["en", "vi"], licence: .init(id: "", commercial: commercial),
                withdrawn: withdrawn.map { .init(reason: $0) }, builds: [build])
        }
        func lack(_ what: String, _ text: String) -> Build.Lack { .init(what: what, text: text) }
        return Catalogue(
            free: 1.1e9,
            models: [
                example("a", Build("a", "Full", "Example", gb: 2.5, done: 1.2, state: "downloading")),
                example("b", Build("b", "Full", "Example", gb: 2.5, state: "waiting")),
                example("c", Build("c", "Full", "Example", gb: 2.5, installed: true, newest: false)),
                example("d", Build("d", "Full", "Example", gb: 2.5, installed: true), withdrawn: "Its licence changed."),
                example("e", Build("e", "Full", "Example", gb: 2.5, done: 1.2, state: "stopped")),
                example("f", Build(
                    "f", "Full", "Example", gb: 2.5, state: "failed", error: "The connection was lost. Nothing is broken.")),
                example("g", Build("g", "Full", "Example", gb: 2.5, lack: lack("space", "Needs 2.5 GB, and 1.1 GB is free."))),
                example("h", Build(
                    "h", "Full", "Example", gb: 9, lack: lack("memory", "Needs a Mac with 32 GB of memory. This one has 16 GB."))),
                example("i", Build("i", "Full", "Example", gb: 2.5, lack: lack("vocula", "Needs Vocula 0.3.0 or newer."))),
                example("j", Build("j", "Full", "Example", gb: 2.5), commercial: "no"),
            ],
            downloads: [])
    }
}

extension Turn {
    /// A tone that swells like speech, in place of a clip.
    static func tone(_ seed: Double) -> Turn {
        let format = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!
        let clip = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 72000)!
        clip.frameLength = 72000
        for frame in 0..<72000 {
            let time = Double(frame) / 24000
            clip.floatChannelData![0][frame] = Float(0.4 * sin(time * 900) * abs(sin(time * 5 + seed) * cos(time * 1.3 + seed * 2)))
        }
        return Turn(sound: clip)
    }
}

extension Round {
    /// Three models that said the same sentence. VoxCPM2 is picked.
    static func rehearsed(_ screen: String, _ catalogue: Catalogue) -> Round {
        var round = Round(
            "Good morning! The coffee is hot, and the train is only ten minutes late.",
            by: catalogue.speakers)
        round.real = .tone(0)
        round.take(.made(.tone(1), seconds: 9), at: 0)
        if screen == "compare-making" { return round }
        round.take(.made(.tone(2), seconds: 11), at: 1)
        round.take(.made(.tone(3), seconds: 14), at: 2)
        round.end()
        if let best = round.clips.first(where: { $0.build.id == "voxcpm2-8bit" }) { round.choose(.one(best.letter)) }
        if screen == "compare-names" { round.show() }
        return round
    }
}
#endif
