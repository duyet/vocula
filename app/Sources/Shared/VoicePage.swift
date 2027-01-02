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
    }

    /// A ready sentence. `kept` is the clip that has it already, so it is played and not made again.
    struct Sentence: Equatable {
        let text: String
        let kept: UUID?
    }

    /// The first `count` lines, each with the newest plain clip this voice has of it.
    /// Another voice's clip never stands in: it would sound like someone else.
    static func sentences(_ lines: [String], voice: String, made: [Made], count: Int = 2) -> [Sentence] {
        lines.prefix(count).map { line in
            let words = line.trimmingCharacters(in: .whitespacesAndNewlines)
            let clip = made.last { $0.plain && $0.voice == voice && $0.text.trimmingCharacters(in: .whitespacesAndNewlines) == words }
            return Sentence(text: line, kept: clip?.id)
        }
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

    /// How good the recordings are, in words. `scores` are out of 100; `problems` is how many recordings have one.
    static func quality(scores: [Int], problems: Int) -> String {
        guard !scores.isEmpty else { return "No recordings yet" }
        let average = Double(scores.reduce(0, +)) / Double(scores.count)
        let base = average >= 80 ? "Clear recordings" : average >= 60 ? "Fair recordings" : "Noisy recordings"
        return problems == 0 ? base : "\(base), \(problems) to check"
    }
}
