import Foundation

/// The rules for the page of a person's own voice. They are kept apart from the views so a test can hold them.
enum VoicePage {
    /// A clip that was made: who said which words, and whether it plays as it is.
    struct Made: Equatable {
        let id: UUID
        let voice: String
        let text: String
        /// Finished, with sound, and without an effect or an error.
        let plain: Bool
        let made: Date
        /// The model that spoke it, if that is known.
        let model: String?
        /// The recordings the voice had when it was made, if that is known.
        var takes: [String]?
    }

    /// Whether a clip plays as it is: it is whole, has sound and no error, and no effect changed it.
    /// A clip that was stopped after its first sentences is not the sentence.
    static func plain(finished: Bool, sound: Bool, failed: Bool, effect: Bool, stopped: Bool) -> Bool {
        finished && sound && !failed && !effect && !stopped
    }

    /// The picks of the voices that are still there. Only for a list of voices that is known for certain:
    /// never for the voices of a device while a Mac, which has the others, is away.
    static func kept<Picks>(_ picks: [String: Picks], among voices: [String]) -> [String: Picks] {
        picks.filter { voices.contains($0.key) }
    }

    /// A ready sentence. `kept` is the clip that has it already, so it is played and not made again.
    struct Sentence: Equatable {
        let text: String
        let kept: UUID?
    }

    /// The first `count` lines, each with the newest plain clip this voice has of it.
    /// Another voice's clip never stands in: it would sound like someone else. Nor does a clip from before the voice
    /// changed: it counts only if it was made after the newest recording of the voice (`recorded`, in seconds since
    /// 1970; the engine keeps whole seconds, so the clip must come in a later one), from the recordings (`takes`)
    /// that the voice has now, and by the model the voice uses now.
    /// Without any of these facts nothing is kept, and the sentence is made again.
    static func sentences(
        _ lines: [String], voice: String, model: String?, recorded: Double?, takes: [String], made: [Made], count: Int = 2
    ) -> [Sentence] {
        lines.prefix(count).map { line in
            let words = line.trimmingCharacters(in: .whitespacesAndNewlines)
            let clip = made.last {
                $0.plain && $0.voice == voice && $0.text.trimmingCharacters(in: .whitespacesAndNewlines) == words
                    && current($0, model: model, recorded: recorded, takes: takes)
            }
            return Sentence(text: line, kept: clip?.id)
        }
    }

    /// Whether a clip still sounds like the voice does now.
    static func current(_ clip: Made, model: String?, recorded: Double?, takes: [String]) -> Bool {
        // A deleted recording lowers the newest date, and a clip made from it would look new.
        guard let model, let recorded, clip.model == model, let used = clip.takes, Set(used) == Set(takes)
        else { return false }
        return clip.made.timeIntervalSince1970 >= recorded.rounded(.down) + 1
    }

    /// A recording the person made, as far as picking one to hear goes.
    struct Recording: Equatable {
        let id: String
        let problem: Bool
    }

    /// Which recordings to offer: the newest first, and the ones with a problem only after those without.
    /// `all` is in the order they were made.
    static func recordings(_ all: [Recording], limit: Int = 2) -> [String] {
        let newest = all.reversed()
        return (newest.filter { !$0.problem } + newest.filter(\.problem)).prefix(limit).map(\.id)
    }
}
