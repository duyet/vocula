import SwiftUI

/// What a recording sounds like, in a word.
enum SoundCheck: String {
    case clean = "Clean"
    case noisy = "Some noise"
    case unused = "Not used"
    /// Made on an iPhone alone, which measures nothing.
    case unchecked = "Not checked yet"
}

/// One measure of a recording on its scale, both from 0 to 1.
struct Measure {
    let title: String
    let value: String
    let at: Double
    let good: ClosedRange<Double>

    init(_ title: String, _ value: String, _ number: Double, scale: ClosedRange<Double>, good: ClosedRange<Double>) {
        func place(_ number: Double) -> Double {
            min(1, max(0, (number - scale.lowerBound) / (scale.upperBound - scale.lowerBound)))
        }
        self.title = title
        self.value = value
        at = place(number)
        self.good = place(good.lowerBound)...place(good.upperBound)
    }
}

extension Quality {
    var check: SoundCheck {
        if issue != nil { return .unused }
        guard let snrDb else { return .unchecked }
        return snrDb < 30 ? .noisy : .clean
    }

    /// The good parts begin where the engine stops refusing a recording; for noise, where it is called clean.
    var measures: [Measure] {
        guard let levelDb, let snrDb else { return [] }
        return [
            Measure("Loudness", String(format: "%.0f dB", levelDb.rounded(.down)), levelDb, scale: -60...0, good: -42...0),
            Measure("Over the noise", String(format: "%.0f dB", snrDb.rounded(.down)), snrDb, scale: 0...50, good: 30...50),
            Measure("Length", String(format: "%.1f s", seconds), seconds, scale: 0...30, good: 2...18),
        ]
    }

    /// The part of a recording that was too loud for the microphone.
    var clipping: String {
        guard let clipped, clipped > 0 else { return "None" }
        return clipped < 0.001 ? "Almost none" : String(format: "%.1f%%", clipped * 100)
    }
}

/// The one thing to do next for a voice: the first that applies.
enum NextStep: Equatable {
    case record, more, better, write(take: String), again(take: String), hear

    var records: Bool { [.record, .more, .better].contains(self) }

    func title(_ voice: Voice) -> String {
        switch self {
        case .record: return voice.takes.isEmpty ? "Nothing recorded yet" : "No recording can be used yet"
        case .more: return "A little more is needed"
        case .better: return "A little more makes it better"
        case .write, .again: return "Good to use"
        case .hear: return "Great, that is enough"
        }
    }

    var reason: String? {
        switch self {
        case .write: return "A recording in use has no words, so the model ignores the words of all of them."
        case .again: return "A recording in use has some noise behind it."
        default: return nil
        }
    }
}

extension Voice {
    /// The recordings the engine joins for the model to copy, in that order.
    func heard(in language: String) -> [Take] {
        (reference[language] ?? reference[""] ?? []).compactMap { id in takes.first { $0.id == id } }
    }

    /// Picked for the language it was said in, or for the one on the page.
    func uses(_ take: Take, in language: String) -> Bool {
        [take.language, language].contains { heard(in: $0).contains { $0.id == take.id } }
    }

    func nextStep(in language: String) -> NextStep {
        let amount = Amount(self), heard = heard(in: language)
        if !takes.contains(where: { $0.quality.issue == nil }) { return .record }
        if amount.seconds < amount.minimum { return .more }
        if !amount.enough { return .better }
        if let take = heard.first(where: { $0.transcript.isEmpty }) { return .write(take: take.id) }
        if let take = heard.first(where: { $0.quality.check == .noisy }) { return .again(take: take.id) }
        return .hear
    }
}

/// The one blue button of a voice's recordings.
struct NextButton: View {
    let model: AppModel
    let voice: Voice

    var body: some View {
        let step = voice.nextStep(in: model.heardIn)
        Button { model.follow(step) } label: {
            Label(title(step), systemImage: symbol(step)).frame(maxWidth: .infinity)
        }
        .buttonStyle(Pill(prominent: true))
        .disabled(model.uploading != nil || step == .hear && model.generating)
    }

    private func title(_ step: NextStep) -> String {
        switch step {
        case .record: return "Record audio"
        case .more, .better: return model.lines.isEmpty ? "Record a little more" : "Read one more line"
        case .write: return "Write down what you say here"
        case .again: return "Record that one again"
        case .hear: return model.standalone ? "Record audio" : "Hear it"
        }
    }

    private func symbol(_ step: NextStep) -> String {
        switch step {
        case .write: return "pencil"
        case .hear: return model.standalone ? "mic.fill" : "play.fill"
        default: return "mic.fill"
        }
    }
}

/// What the model is given to copy: the recordings in use, each as wide as it is long.
struct HeardStrip: View {
    let model: AppModel
    let voice: Voice
    #if os(macOS)
    private let height: CGFloat = 38
    #else
    private let height: CGFloat = 44
    #endif

    var body: some View {
        let takes = voice.heard(in: model.heardIn)
        let seconds = takes.reduce(0) { $0 + $1.quality.seconds }
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text("What the model hears in \(Language.name(model.heardIn))").fontWeight(.semibold)
                Spacer(minLength: 8)
                Text(String(format: "%.1f s", seconds)).monospacedDigit().foregroundStyle(Theme.muted)
            }
            GeometryReader { space in
                let room = space.size.width - 3 * CGFloat(takes.count - 1)
                HStack(spacing: 3) {
                    ForEach(takes) { take in
                        part(take).frame(width: max(0, room * take.quality.seconds / seconds))
                    }
                }
            }
            .frame(height: height)
            Text(caption(takes)).font(.footnote).foregroundStyle(Theme.muted)
        }
        .font(.callout)
        .task(id: takes.map(\.id)) { await model.draw(takes) }
    }

    private func part(_ take: Take) -> some View {
        let noisy = take.quality.check == .noisy
        let shape = RoundedRectangle(cornerRadius: 9)
        return Button { model.inspect(take) } label: {
            TakeWave(peaks: model.takePeaks[take.id] ?? [], color: noisy ? Theme.muted : Theme.accent)
                .padding(.horizontal, 6).padding(.vertical, 6)
                .background(noisy ? Theme.bubble : Theme.accent.opacity(0.14), in: shape)
                .overlay { if model.inspecting == take.id { shape.strokeBorder(Theme.ink, lineWidth: 2) } }
                .contentShape(shape)
        }
        .buttonStyle(Press())
        .accessibilityLabel("\(take.transcript.isEmpty ? "No words written down" : take.transcript), \(take.quality.check.rawValue)")
        .accessibilityHint("Shows its measures in the list")
    }

    private func caption(_ takes: [Take]) -> String {
        let noisy = takes.filter { $0.quality.check == .noisy }.count, clean = takes.count - noisy
        func count(_ number: Int, _ kind: String) -> String { "\(number) \(kind)recording\(number == 1 ? "" : "s")" }
        if noisy == 0 { return count(clean, "clean ") }
        return clean == 0 ? count(noisy, "") + " with some noise" : count(clean, "clean ") + ", \(noisy) with some noise"
    }
}

/// What the checks leave to the person.
struct ListenYourself: View {
    var body: some View {
        Text("Vocula checks loudness, noise, clipping and length. It does not notice echo, music or another person: listen once yourself.")
            .font(.footnote).foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The word for a recording. A tap opens its measures, if there are any.
struct SoundWord: View {
    let model: AppModel
    let take: Take

    var body: some View {
        if take.quality.measures.isEmpty {
            word
        } else {
            Button { model.inspect(take) } label: {
                word
                    #if os(iOS)
                    .frame(minHeight: 44)
                    #endif
                    .contentShape(Rectangle())
            }
            .buttonStyle(Press())
            .help("How it was measured")
            .accessibilityHint(model.inspecting == take.id ? "Hides its measures" : "Shows its measures")
        }
    }

    private var word: some View {
        let check = take.quality.check
        return Text(check.rawValue)
            .fontWeight(check == .noisy ? .semibold : .regular)
            .foregroundStyle(check == .unused ? Theme.record : check == .unchecked ? Theme.muted : Theme.ink)
    }
}

/// The four measures of a recording, each with its good part in grey.
struct Measures: View {
    let quality: Quality
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let column = GridItem(.flexible(), spacing: 20, alignment: .top)
        LazyVGrid(columns: size.isAccessibilitySize ? [column] : [column, column], spacing: 12) {
            ForEach(quality.measures, id: \.title) { scale($0) }
            VStack(alignment: .leading, spacing: 2) {
                line("Clipping", quality.clipping)
                Text("The grey part is good.").foregroundStyle(Theme.muted)
            }
            .accessibilityElement(children: .combine)
        }
        .font(.footnote)
    }

    private func line(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 4)
            Text(value).monospacedDigit().foregroundStyle(Theme.muted)
        }
    }

    private func scale(_ measure: Measure) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            line(measure.title, measure.value)
            GeometryReader { space in
                let width = space.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.bubble).frame(height: 6)
                    Capsule().fill(Theme.muted.opacity(0.5))
                        .frame(width: width * (measure.good.upperBound - measure.good.lowerBound), height: 6)
                        .offset(x: width * measure.good.lowerBound)
                    Capsule().fill(Theme.accent).frame(width: 4, height: 14)
                        .offset(x: (width - 4) * measure.at)
                }
            }
            .frame(height: 14)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(measure.title)
        .accessibilityValue("\(measure.value), \(measure.good.contains(measure.at) ? "good" : "outside the good part")")
    }
}
