import AVFoundation
import SwiftUI

/// The page where one sentence is said by several models, for the voice on the page.
struct Comparison {
    var text: String
    /// The person's own choice, over what was detected.
    var spoken: String?
    /// Nil while the sentence is being chosen.
    var round: Round?
}

/// One sentence by several models. They go by letters until the person has said which sounds most like them.
struct Round: Identifiable {
    enum Phase { case making, listening, shown }
    enum Pick: Equatable { case one(String), same }
    enum Outcome { case coming, made(Turn, seconds: Double), failed(String) }

    struct Clip: Identifiable {
        let letter: String
        let build: Build
        var outcome = Outcome.coming

        var id: String { letter }
        var name: String { build.name ?? build.label }
        var coming: Bool { if case .coming = outcome { return true } else { return false } }
        var sound: Turn? { if case .made(let sound, _) = outcome { return sound } else { return nil } }
    }

    /// All that the page says about a clip, so that nothing else can give a model away.
    struct Row: Identifiable, Equatable {
        let id: String
        let title: String
        var detail = ""
        var size = ""
        var picked = false
        let plays: Bool
    }

    /// Stands for the recording in `playing`.
    static let real = "real"

    let id = UUID()
    let text: String
    private(set) var clips: [Clip]
    /// A recording of the person, as nobody knows their own voice well from memory.
    var real: Turn?
    private(set) var phase = Phase.making
    private(set) var pick: Pick?
    /// What is heard just now: a letter, or `real`.
    var playing: String?
    /// Why the clips ended early.
    var problem: String?

    /// The letters are dealt out anew each time.
    init(_ text: String, by builds: [Build]) {
        self.text = text
        clips = zip("ABCD", builds.shuffled()).map { Clip(letter: String($0), build: $1) }
    }

    // MARK: What happens

    mutating func take(_ outcome: Outcome, at index: Int) {
        if clips.indices.contains(index) { clips[index].outcome = outcome }
    }

    /// Nothing more comes. One clip alone cannot be compared, so then there is nothing to hide.
    mutating func end() {
        clips.removeAll(where: \.coming)
        phase = made.count > 1 ? .listening : .shown
        if phase == .shown { pick = nil }
    }

    mutating func choose(_ pick: Pick) {
        if phase != .shown { self.pick = pick }
    }

    var canShow: Bool { phase == .listening && pick != nil }

    mutating func show() {
        if canShow { phase = .shown }
    }

    func sound(_ id: String) -> Turn? {
        var sound = id == Self.real ? real : clips.first { $0.id == id }?.sound
        sound?.playing = playing == id ? 0 : nil
        return sound
    }

    // MARK: What the page says

    var made: [Clip] { clips.filter { $0.sound != nil } }

    /// The one that was picked, and after "The same" the smallest. Nil before the names are shown.
    var winner: Clip? {
        guard phase == .shown, let pick else { return nil }
        switch pick {
        case .one(let letter): return clips.first { $0.letter == letter }
        case .same: return made.min { $0.build.bytes < $1.build.bytes }
        }
    }

    var title: String {
        guard phase == .shown else { return "Which sounds most like you?" }
        guard let winner else { return "It takes two clips to compare" }
        return pick == .same ? "They sound the same to you" : "You picked \(winner.name)"
    }

    /// "Making B, 2 of 3"
    var progress: String {
        clips.firstIndex(where: \.coming).map { "Making \(clips[$0].letter), \($0 + 1) of \(clips.count)" } ?? "Almost done"
    }

    /// `picks` counts what was picked for this voice, by the names of the models.
    func hint(_ picks: [String: Int]) -> String {
        guard phase == .shown else { return "Same voice, same words, same loudness, in a random order." }
        guard let winner else { return problem ?? "" }
        if pick == .same { return "Then the smallest is enough: \(winner.name), \(gigabytes(winner.build.bytes))." }
        let counts = picks.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map { "\($0.key) \($0.value)" }
        return "Your picks so far: \(counts.joined(separator: ", ")). One sentence is luck, three are a choice."
    }

    /// With the names, the pick comes first.
    var rows: [Row] {
        let picked = pick == .same ? nil : winner?.letter
        let order = clips.filter { $0.letter == picked } + clips.filter { $0.letter != picked }
        return order.map { clip in
            guard phase == .shown else {
                if case .failed = clip.outcome { return Row(id: clip.id, title: "\(clip.letter) could not say this", plays: false) }
                return Row(id: clip.id, title: clip.letter, plays: clip.sound != nil)
            }
            var detail = (clip.letter == picked ? "Your pick. " : "") + "Was \(clip.letter). "
            switch clip.outcome {
            case .made(_, let seconds): detail += "Took \(max(1, Int(seconds.rounded()))) s"
            case .failed(let why): detail += "Could not say this. \(why)"
            case .coming: break
            }
            return Row(
                id: clip.id, title: clip.name, detail: detail, size: gigabytes(clip.build.bytes),
                picked: clip.letter == picked, plays: clip.sound != nil)
        }
    }
}

extension Turn {
    /// A sound to play and draw, which is no clip of the person's.
    init(sound: AVAudioPCMBuffer) {
        self.init(voiceID: "", voiceName: "", text: "", clips: [sound], peaks: Player.peaks(sound, count: 80))
    }
}

// MARK: The page

struct CompareView: View {
    let model: AppModel
    @Environment(\.accessibilityReduceMotion) private var still
    @Namespace private var letters

    #if os(macOS)
    private let column: CGFloat = 520, orb: CGFloat = 88, play: CGFloat = 32
    #else
    private let column: CGFloat = 560, orb: CGFloat = 92, play: CGFloat = 44
    #endif

    var body: some View {
        ScrollView {
            if let comparison = model.comparison, let voice = model.voice {
                VStack(spacing: 16) {
                    VoiceOrb(
                        palette: model.palette(of: voice), active: comparison.round?.playing != nil, level: model.player.level(at:))
                        .frame(width: orb, height: orb)
                        .accessibilityHidden(true)
                    if let round = comparison.round { page(round, voice) } else { setup(voice) }
                }
                .frame(maxWidth: column)
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 28)
                .frame(maxWidth: .infinity)
                .animation(still ? nil : Theme.move, value: comparison.round?.id)
                .animation(still ? nil : Theme.move, value: comparison.round?.rows)
                .animation(still ? nil : Theme.move, value: comparison.round?.phase)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func title(_ text: String) -> some View {
        Text(text).font(Theme.display(22)).tracking(-0.4).multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader)
    }

    private func aside(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
    }

    /// On an iPhone a button is as wide as the page.
    private func label(_ text: String) -> some View {
        #if os(iOS)
        return Text(text).frame(maxWidth: model.wide ? nil : .infinity)
        #else
        return Text(text)
        #endif
    }

    /// Side by side where they fit, or one under the other.
    private func buttons(@ViewBuilder _ content: () -> some View) -> some View {
        let all = content()
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { all }
            VStack(spacing: 8) { all }
        }
    }

    // MARK: Before

    @ViewBuilder private func setup(_ voice: Voice) -> some View {
        let contest = model.contest, out = contest.out.map { "\($0.build.name ?? $0.build.label) \($0.why)." }
        if contest.models.count > 1 {
            VStack(spacing: 8) {
                title("Which sounds most like you?")
                aside("\(listed(contest.models.map { $0.name ?? $0.label })) say one sentence. You hear them without their names first.")
            }
            sentence
            VStack(spacing: 10) {
                Button { model.compare() } label: { label("Compare \(contest.models.count) models") }
                    .buttonStyle(Pill(prominent: true))
                    .disabled(!model.canCompare)
                #if os(iOS)
                if model.unlock.limited { aside("This counts as one of your free clips.") }
                #endif
                if !out.isEmpty { aside("Left out: " + out.joined(separator: " ")) }
            }
        } else {
            VStack(spacing: 8) {
                title("Get a second model to compare")
                aside(out.isEmpty ? "Two models say the same sentence, and you pick the one that sounds most like you." : out.joined(separator: " "))
            }
            Button { model.endComparison() } label: { label("See the models") }.buttonStyle(Pill(prominent: true))
        }
    }

    private var sentence: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(
                "A sentence to compare",
                text: Binding(get: { model.comparison?.text ?? "" }, set: { model.comparison?.text = $0 }), axis: .vertical)
                .textFieldStyle(.plain).font(.title3).lineLimit(2...6)
                .padding(.horizontal, 6).padding(.top, 4)
            HStack(spacing: 0) {
                LanguageMenu(languages: model.catalogue?.compared ?? [], selected: model.comparedLanguage) { model.compare(in: $0) }
                Spacer(minLength: 0)
                Button { model.changeSentence() } label: { Tool(symbol: "shuffle") }
                    .buttonStyle(Press())
                    .help("Another sentence").accessibilityLabel("Another sentence")
            }
        }
        .padding(10).card()
    }

    // MARK: Listening

    @ViewBuilder private func page(_ round: Round, _ voice: Voice) -> some View {
        VStack(spacing: 8) {
            title(round.title)
            Text("“\(round.text)”").foregroundStyle(Theme.muted).multilineTextAlignment(.center)
        }
        VStack(spacing: 8) {
            if round.real != nil {
                line(.init(id: Round.real, title: "You, for real", detail: "One of your recordings", plays: true), round)
                    .padding(.horizontal, 12)
            }
            ForEach(round.rows) { row in
                line(row, round).padding(.horizontal, 12).padding(.vertical, 8).card()
                    .overlay { if row.picked { RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.ink, lineWidth: 2) } }
            }
        }
        if round.phase != .shown { picker(round) }
        let hint = round.hint(model.named(picks: voice.id))
        if !hint.isEmpty { aside(hint).monospacedDigit() }
        switch round.phase {
        case .making:
            HStack(spacing: 8) {
                ForkMark(size: 24, humming: true).frame(width: 30, height: 30)
                Text(round.progress).monospacedDigit().foregroundStyle(Theme.muted)
                Button("Stop") { Task { await model.cancel() } }.buttonStyle(Pill(wide: false))
            }
        case .listening:
            Button { model.showNames() } label: { label("Show the names") }
                .buttonStyle(Pill(prominent: true)).disabled(!round.canShow)
        case .shown:
            let build = round.winner?.build, speaks = build != nil && build?.id == model.catalogue?.speaker(for: voice)?.id
            if speaks {
                Label("Speaks for \(voice.name)", systemImage: "checkmark.circle.fill")
                    .fontWeight(.semibold).foregroundStyle(Theme.accentText)
            }
            buttons {
                if let build, !speaks {
                    Button { Task { await model.choose(model: build.id) } } label: { label("Use it for \(voice.name)") }
                        .buttonStyle(Pill(prominent: true))
                }
                Button { model.beginComparison() } label: { label("Another sentence") }
                    .buttonStyle(Pill(prominent: build == nil || speaks))
            }
        }
    }

    private func line(_ row: Round.Row, _ round: Round) -> some View {
        let sound = round.sound(row.id), playing = sound?.playing != nil
        return HStack(spacing: 12) {
            Button { model.hear(row.id) } label: {
                Image(systemName: playing ? "stop.fill" : "play.fill")
                    .font(.footnote.weight(.semibold)).foregroundStyle(Theme.accentText)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: play, height: play)
                    .background(Theme.accent.opacity(0.12), in: Circle())
            }
            .buttonStyle(Press())
            .disabled(!row.plays).opacity(row.plays ? 1 : 0.4)
            .accessibilityLabel(playing ? "Stop \(row.title)" : "Play \(row.title)")
            VStack(alignment: .leading, spacing: 1) {
                Text(row.title).fontWeight(.semibold)
                if !row.detail.isEmpty { Text(row.detail).font(.footnote).foregroundStyle(Theme.muted) }
            }
            .frame(maxWidth: row.detail.isEmpty && row.plays ? nil : .infinity, alignment: .leading)
            if row.detail.isEmpty, let sound { ClipWave(model: model, turn: sound) } else { Spacer(minLength: 0) }
            if !row.size.isEmpty { Text(row.size).font(.footnote).monospacedDigit().foregroundStyle(Theme.muted) }
        }
    }

    private func picker(_ round: Round) -> some View {
        func choice(_ title: String, _ label: String, _ pick: Round.Pick, _ can: Bool) -> some View {
            Button(title) { model.pick(pick) }
                .buttonStyle(Choice(chosen: round.pick == pick, row: letters))
                .accessibilityLabel(label)
                .accessibilityAddTraits(round.pick == pick ? .isSelected : [])
                .disabled(!can).opacity(can ? 1 : 0.4)
        }
        return HStack(spacing: 6) {
            ForEach(round.rows) { row in
                choice(row.id, "\(row.id) sounds most like me", .one(row.id), row.plays)
            }
            choice("The same", "They sound the same", .same, round.made.count > 1)
        }
        .animation(still ? nil : Theme.move, value: round.pick)
    }
}
