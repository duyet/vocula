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
    let size: CGFloat
    var alignment = TextAlignment.center

    var body: some View {
        let heard = model.wordsHeard
        return model.line.split(separator: " ").enumerated()
            .reduce(Text("")) { text, word in
                let color = !model.recording || !model.liveWords ? Theme.ink
                    : word.offset < heard ? Theme.ink : word.offset == heard ? Theme.accentText : Theme.muted
                return text + Text((word.offset == 0 ? "" : " ") + word.element).foregroundColor(color)
            }
            .font(Theme.display(size))
            .tracking(-0.5)
            .lineSpacing(6)
            .multilineTextAlignment(alignment)
            .animation(.easeInOut(duration: 0.18), value: heard)
    }
}

/// The whole text in large type. Where it does not fit, it moves along with the voice, so that the
/// word to say next stays in the middle and nobody has to touch the screen.
struct Passage: View {
    let model: AppModel
    #if os(macOS)
    private let size: CGFloat = 26
    #else
    private let size: CGFloat = 28
    #endif
    /// Places to scroll to, evenly down the text. It has no lines of its own to ask for.
    private let steps = 40

    var body: some View {
        ViewThatFits(in: .vertical) {
            text
            ScrollViewReader { place in
                ScrollView {
                    text.background {
                        VStack(spacing: 0) { ForEach(0..<steps, id: \.self) { Color.clear.id($0) } }
                    }
                }
                .scrollIndicators(.hidden)
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 20)
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 36)
                    }
                }
                .onChange(of: model.wordsHeard) { follow(place) }
                .onChange(of: model.recording) { follow(place) }
            }
        }
    }

    private var text: some View {
        PracticeLine(model: model, size: size, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 16)
    }

    private func follow(_ place: ScrollViewProxy) {
        let words = AppModel.words(model.line).count
        guard words > 0 else { return }
        withAnimation(.smooth(duration: 0.7)) {
            place.scrollTo(min(steps - 1, steps * model.wordsHeard / words), anchor: .center)
        }
    }
}
