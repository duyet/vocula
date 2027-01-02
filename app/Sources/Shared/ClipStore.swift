import AVFoundation

/// Every clip made on this device, kept so that it can be heard and shared on another day.
/// Each has a folder with its words, the whole clip, and the sound of every sentence, which lets
/// the words light up again.
struct ClipStore {
    var folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Clips")

    private struct Words: Codable {
        let voice: String
        let name: String
        let text: String
        let sentences: [String]
        let marks: [[Mark]]
        let peaks: [Float]
        let duration: Double
        let effect: String
        let made: Date
        var model: String?
        var takes: [String]?
        /// Stopped before the end: only what was said until then.
        var stopped: Bool?
    }

    private func place(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString) }
    private func whole(_ id: UUID) -> URL { place(id).appendingPathComponent("clip.wav") }

    /// The oldest first. One that cannot be read is left out, and the rest still show.
    func turns() -> [Turn] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.compactMap { name in
            guard let id = UUID(uuidString: name),
                  let data = try? Data(contentsOf: place(id).appendingPathComponent("words.json")),
                  let words = try? JSONDecoder().decode(Words.self, from: data)
            else { return nil }
            var turn = Turn(id: id, voiceID: words.voice, voiceName: words.name, text: words.text, made: words.made)
            turn.model = words.model
            turn.takes = words.takes
            turn.stopped = words.stopped == true
            turn.sentences = words.sentences
            turn.marks = words.marks
            turn.peaks = words.peaks
            turn.total = words.sentences.count
            turn.duration = words.duration
            turn.effect = VoiceEffect(rawValue: words.effect) ?? .normal
            turn.file = whole(id)
            turn.finished = true
            return turn
        }
        .sorted { $0.made < $1.made }
    }

    /// The sound of each sentence of a stored clip. Read only to play it.
    func sounds(of turn: Turn) throws -> [AVAudioPCMBuffer] {
        try turn.sentences.indices.map { try Player.load(place(turn.id).appendingPathComponent("\($0).wav")) }
    }

    /// Returns where the whole clip is now. One that was stopped has no file, only what was said until then.
    func keep(_ turn: Turn) throws -> URL {
        let place = place(turn.id)
        if !FileManager.default.fileExists(atPath: place.path) {
            try makePrivateFolder(folder)
            // Under another name until it is whole, so half a clip is never listed.
            let draft = folder.appendingPathComponent("draft")
            try? FileManager.default.removeItem(at: draft)
            try FileManager.default.createDirectory(at: draft, withIntermediateDirectories: true)
            for (index, clip) in turn.clips.enumerated() {
                try writeAudio([clip], to: draft.appendingPathComponent("\(index).wav"))
            }
            let whole = draft.appendingPathComponent("clip.wav")
            if let file = turn.file {
                try FileManager.default.copyItem(at: file, to: whole)
            } else {
                try writeAudio(turn.clips, to: whole)
            }
            try FileManager.default.moveItem(at: draft, to: place)
        }
        let words = Words(
            voice: turn.voiceID, name: turn.voiceName, text: turn.text, sentences: turn.sentences, marks: turn.marks,
            peaks: turn.peaks, duration: turn.duration ?? 0, effect: turn.effect.rawValue, made: turn.made,
            model: turn.model, takes: turn.takes, stopped: turn.stopped ? true : nil)
        try JSONEncoder().encode(words).write(to: place.appendingPathComponent("words.json"), options: .atomic)
        return whole(turn.id)
    }

    func delete(_ id: UUID) { try? FileManager.default.removeItem(at: place(id)) }

    func deleteAll() { try? FileManager.default.removeItem(at: folder) }
}

/// A folder that stays on the device: the app promises so, and it is left out of iCloud backups.
func makePrivateFolder(_ url: URL) throws {
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    var folder = url
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try folder.setResourceValues(values)
}

/// One file of 16-bit sound.
func writeAudio(_ buffers: [AVAudioPCMBuffer], to url: URL) throws {
    guard let format = buffers.first?.format else { throw EngineError("There is nothing to speak.") }
    try? FileManager.default.removeItem(at: url)
    let settings: [String: Any] = [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: format.sampleRate,
        AVNumberOfChannelsKey: format.channelCount, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
    ]
    // Released when this function returns, which finishes the file.
    let file = try AVAudioFile(
        forWriting: url, settings: settings, commonFormat: format.commonFormat, interleaved: format.isInterleaved)
    for buffer in buffers { try file.write(from: buffer) }
}
