import SwiftUI

/// A clip's words, dark once said. Drawn again when a word starts, not on every frame.
struct SpokenWords: View {
    let turn: Turn
    let began: Date?

    /// Short text is large, and a long one still fits beside the controls.
    var size: CGFloat { turn.text.count < 90 ? 28 : turn.text.count < 220 ? 22 : 17 }

    var body: some View {
        if let playing = turn.playing, let began, turn.sounding {
            let marks = turn.marks.indices.contains(playing) ? turn.marks[playing] : []
            TimelineView(.explicit([began] + marks.map { began.addingTimeInterval($0.start) })) { moment in
                // A hair late, so that a mark's own moment counts as reached.
                let elapsed = moment.date.timeIntervalSince(began) + 0.001
                if let reading = Reading(
                    text: turn.text, sentences: turn.sentences, marks: turn.marks, sentence: playing, elapsed: elapsed) {
                    text(reading)
                } else {
                    Text(turn.text)
                }
            }
        } else {
            Text(turn.text).foregroundStyle(turn.finished ? Theme.ink : Theme.muted)
        }
    }

    private func text(_ reading: Reading) -> Text {
        func part(_ words: Substring, _ color: Color) -> AttributedString {
            var part = AttributedString(String(words))
            part.foregroundColor = color
            return part
        }
        var now = part(reading.text[reading.now], Theme.accentText)
        now.backgroundColor = Theme.accent.opacity(0.14)
        return Text(
            part(reading.text[..<reading.now.lowerBound], Theme.ink) + now
                + part(reading.text[reading.now.upperBound...], Theme.muted))
    }
}

/// The text to read aloud, with words lighting up as they are heard.
struct PracticeLine: View {
    let model: AppModel
    var size = 28.0

    var body: some View {
        let heard = model.wordsHeard
        return model.line.split(separator: " ").enumerated()
            .reduce(Text("")) { text, word in
                let color = !model.recording || !model.liveWords ? Theme.ink
                    : word.offset < heard ? Theme.ink : word.offset == heard ? Theme.accentText : Theme.muted
                return text + Text((word.offset == 0 ? "" : " ") + word.element).foregroundColor(color)
            }
            .font(Theme.display(model.line.count < 90 ? size : min(size, 22)))
            .tracking(-0.5)
            .lineSpacing(4)
            .multilineTextAlignment(.center)
            .animation(.easeInOut(duration: 0.18), value: heard)
    }
}
