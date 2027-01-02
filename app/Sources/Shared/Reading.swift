import Foundation

/// Where a word starts: in the sound, in seconds, and in its sentence, in UTF-16 units.
struct Mark: Codable, Equatable {
    let start: Double
    let from: Int
    let to: Int
}

/// The part of a text being said right now. What comes before it was said, and the rest was not.
struct Reading: Equatable {
    /// The words as they are shown. The text as it was typed, unless the engine changed it.
    let text: String
    let now: Range<String.Index>

    /// `sentence` is the one being heard, and `elapsed` the seconds since it started. Without marks
    /// for its words the whole sentence counts as being said.
    init?(text: String, sentences: [String], marks: [[Mark]], sentence: Int, elapsed: Double) {
        guard sentences.indices.contains(sentence) else { return nil }
        var spans = Self.spans(of: sentences, in: text)
        var shown = text
        if spans == nil {
            shown = sentences.joined(separator: " ")
            spans = Self.spans(of: sentences, in: shown)
        }
        guard let span = spans?[sentence] else { return nil }
        self.text = shown
        let words = marks.indices.contains(sentence) ? marks[sentence] : []
        guard !words.isEmpty else {
            now = span
            return
        }
        guard let word = words.last(where: { $0.start <= elapsed }) else {
            now = span.lowerBound..<span.lowerBound  // A moment of silence before the first word.
            return
        }
        let units = shown.utf16
        let end = units.index(span.lowerBound, offsetBy: word.to, limitedBy: span.upperBound) ?? span.upperBound
        now = (units.index(span.lowerBound, offsetBy: word.from, limitedBy: end) ?? end)..<end
    }

    private static func spans(of sentences: [String], in text: String) -> [Range<String.Index>]? {
        var from = text.startIndex
        var found: [Range<String.Index>] = []
        for sentence in sentences {
            guard let span = text.range(of: sentence, range: from..<text.endIndex) else { return nil }
            found.append(span)
            from = span.upperBound
        }
        return found
    }
}
