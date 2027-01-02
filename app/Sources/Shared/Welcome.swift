import SwiftUI

/// The first page, once: what the app does, shown by doing it, and one button to begin.
struct Welcome: View {
    let model: AppModel

    @StateObject private var show = Show()
    @Environment(\.accessibilityReduceMotion) private var still
    @Watched() private var watched
    #if os(macOS)
    private let roomy = true
    private let orb: CGFloat = 170
    #else
    private var roomy: Bool { model.wide }
    private var orb: CGFloat { roomy ? 220 : 128 }
    #endif

    var body: some View {
        GeometryReader { space in
            ScrollView {
                Group {
                    if roomy {
                        HStack(spacing: 44) {
                            stage.frame(maxWidth: 340)
                            VStack(alignment: .leading, spacing: 24) { words }.frame(maxWidth: 340, alignment: .leading)
                        }
                    } else {
                        VStack(spacing: 24) {
                            stage
                            words
                        }
                        .frame(maxWidth: 420)
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, minHeight: space.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Theme.background.ignoresSafeArea())
    }

    // MARK: The show

    /// The voice, and under it what is typed or said.
    private var stage: some View {
        live { scene in
            VStack(spacing: 16) {
                VoiceOrb(
                    palette: .of(0), form: Show.acts[0].kind == .reading && scene.act == 0 ? scene.part : 1,
                    active: scene.kind != .typing, level: { show.level(at: $0) })
                    .frame(width: orb, height: orb)
                VStack(alignment: .leading, spacing: 10) {
                    Label(scene.kind.caption, systemImage: scene.kind.symbol)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(scene.kind == .reading ? Theme.record : Theme.accentText)
                        .contentTransition(.symbolEffect(.replace))
                    // The whole sentence holds the room, so that nothing moves while it is typed.
                    Text(scene.line).hidden()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(alignment: .topLeading) { scene.words }
                        .font(Theme.display(19))
                }
                .padding(16)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22))
                .overlay(RoundedRectangle(cornerRadius: 22).stroke(Theme.line))
                .shadow(color: .black.opacity(0.06), radius: 14, y: 6)
            }
            .animation(Theme.move, value: scene.act)
        }
        .accessibilityHidden(true)
    }

    private var steps: some View {
        live { scene in
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Show.acts.indices, id: \.self) { index in
                    let now = still || index == scene.act
                    HStack(spacing: 12) {
                        Image(systemName: Show.acts[index].kind.symbol)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(now ? Theme.onAccent : Theme.muted)
                            .frame(width: 34, height: 34)
                            .background(now ? Theme.accent : Theme.bubble, in: Circle())
                        Text(Show.acts[index].step)
                            .fontWeight(now ? .semibold : .regular)
                            .foregroundStyle(now ? Theme.ink : Theme.muted)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .animation(Theme.move, value: scene.act)
        }
    }

    /// Words change a dozen times a second at most. The voice keeps its own, faster time.
    private func live(@ViewBuilder _ content: @escaping (Show.Scene) -> some View) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12, paused: still || !watched)) { frame in
            content(still ? Show.end : show.scene(at: frame.date))
        }
    }

    // MARK: The words

    @ViewBuilder private var words: some View {
        Text(Show.title)
            .font(Theme.display(32)).tracking(-0.8)
            .multilineTextAlignment(roomy ? .leading : .center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
        steps
        VStack(alignment: roomy ? .leading : .center, spacing: 6) {
            #if os(macOS)
            Button(model.voices.isEmpty ? "Make my voice" : "Start", action: model.begin)
                .buttonStyle(Pill(prominent: true)).keyboardShortcut(.defaultAction)
            Text("It all happens on this Mac. Your voice stays here.")
                .font(.footnote).foregroundStyle(Theme.muted).padding(.top, 6)
            #else
            Button(action: model.begin) { Text("Start").frame(maxWidth: roomy ? 200 : .infinity) }
                .buttonStyle(Pill(prominent: true))
            Button("Use my own voice, with a Mac") {
                model.begin()
                model.showMac()
            }
            .font(.callout).linkStyle()
            #endif
        }
    }
}

/// What happens on the first page, over and over.
@MainActor
final class Show: ObservableObject {
    enum Kind {
        case reading, typing, hearing, changing

        var symbol: String {
            switch self {
            case .reading: "mic.fill"
            case .typing: "keyboard"
            case .hearing: "speaker.wave.2.fill"
            case .changing: "square.and.arrow.up"
            }
        }

        var caption: String {
            switch self {
            case .reading: "You read aloud"
            case .typing: "You type"
            case .hearing: "You hear"
            case .changing: "Chipmunk, ready to share"
            }
        }
    }

    struct Act {
        let kind: Kind
        let step: String
        let line: String
        let seconds: Double
    }

    /// One moment: which act, and how much of it is over, from 0 to 1.
    struct Scene {
        let act: Int
        let part: Double
        @MainActor var kind: Kind { Show.acts[act].kind }
        @MainActor var line: String { Show.acts[act].line }

        /// Typed letter by letter, or lit word by word as it is said.
        @MainActor var words: Text {
            let done = min(1, part / 0.85)  // Then it rests for a moment.
            if kind == .typing {
                return Text(line.prefix(Int(done * Double(line.count)))).foregroundColor(Theme.ink)
                    + Text(part < 0.85 ? "|" : "").foregroundColor(Theme.accentText)
            }
            let all = line.split(separator: " ")
            let said = Int(done * Double(all.count))
            return all.enumerated().reduce(Text("")) { text, word in
                let color = word.offset < said ? Theme.ink : word.offset == said ? Theme.accentText : Theme.muted
                return text + Text((word.offset == 0 ? "" : " ") + word.element).foregroundColor(color)
            }
        }
    }

    #if os(macOS)
    static let title = "Your Mac can speak in your voice"
    static let acts = [
        Act(kind: .reading, step: "Read one text aloud", line: "The quiet river carried every word back to us.", seconds: 4),
        Act(kind: .typing, step: "Type anything", line: "Happy birthday, Mum! I will call you tonight.", seconds: 3),
        Act(kind: .hearing, step: "Hear it in your own voice", line: "Happy birthday, Mum! I will call you tonight.", seconds: 4),
    ]
    #else
    static let title = "Type it, and hear it spoken"
    static let acts = [
        Act(kind: .typing, step: "Type anything", line: "Dinner is ready, and this time nothing is burnt.", seconds: 3),
        Act(kind: .hearing, step: "Hear it read aloud", line: "Dinner is ready, and this time nothing is burnt.", seconds: 4),
        Act(kind: .changing, step: "Add an effect, and share the clip", line: "Dinner is ready, and this time nothing is burnt.", seconds: 3),
    ]
    #endif

    /// For those who asked for less motion.
    static let end = Scene(act: acts.count - 1, part: 1)

    private let began = Date()

    func scene(at date: Date) -> Scene { Self.scene(after: date.timeIntervalSince(began)) }

    static func scene(after seconds: Double) -> Scene {
        var left = max(0, seconds).truncatingRemainder(dividingBy: acts.reduce(0) { $0 + $1.seconds })
        for (index, act) in acts.enumerated() {
            if left < act.seconds { return Scene(act: index, part: left / act.seconds) }
            left -= act.seconds
        }
        return end
    }

    /// As loud as a sentence would be: it swells with each syllable, and is quiet while one types.
    func level(at date: Date) -> Double {
        let scene = scene(at: date)
        guard scene.kind != .typing, scene.part < 0.85 else { return 0 }
        let time = date.timeIntervalSince(began)
        return 0.45 + 0.3 * sin(time * 17) * sin(time * 3.1)
    }
}
