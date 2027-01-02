import SwiftUI

/// The models on the Mac, and those one can get for it.
struct ModelsLibrary: View {
    @Bindable var model: AppModel
    let catalogue: Catalogue

    var body: some View {
        let shown = model.shelf.sorted(catalogue.models.filter(model.shelf.shows))
        let here = shown.filter { $0.builds.contains { $0.installed || $0.busy } }
        let first = catalogue.speakers.isEmpty && !catalogue.busy
            ? shown.first { $0.builds.contains { $0.default == true } } : nil
        let more = shown.filter { listing in !here.contains { $0.id == listing.id } && listing.id != first?.id }
        let hidden = catalogue.models.count - shown.count
        return VStack(alignment: .leading, spacing: 0) {
            tools
            if model.modelGone, !model.standalone, let voice = model.voice, let now = catalogue.speaker(for: voice) {
                Text("The model chosen for \(voice.name) is not available any more. \(now.name ?? now.label) speaks for it.")
                    .foregroundStyle(Theme.muted).padding(.top, 10)
            }
            if let first { section("Your voice needs a model", [first], prominent: true) }
            section(Self.here, here)
            section("More models", more)
            if shown.isEmpty {
                VStack(spacing: 12) {
                    Text(model.shelf.nothing(Language.name)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                    Button("Clear the filter") { model.shelf.clear() }.buttonStyle(Pill())
                }
                .frame(maxWidth: .infinity).padding(.top, 60)
            } else if hidden > 0 {
                HStack(spacing: 4) {
                    Text("\(hidden) hidden.").foregroundStyle(Theme.muted)
                    Button("Show all") { model.shelf.clear() }.linkStyle()
                }
                .font(.subheadline).frame(maxWidth: .infinity).padding(.top, 14)
            }
            if catalogue.busy {
                Text(meanwhile)
                    .font(.subheadline).foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity).padding(.top, 14)
            }
        }
    }

    #if os(macOS)
    private static let here = "On this Mac"
    private let meanwhile = "You can go on speaking meanwhile. The square stops the download."
    #else
    private static let here = "On your Mac"
    private var meanwhile: String {
        let coming = catalogue.builds.filter(\.busy).map { $0.name ?? $0.label }
        return "Your Mac is getting \(listed(coming)). You can go on speaking meanwhile."
    }
    #endif

    /// With fewer words on a narrow screen, or with large text.
    private var tools: some View {
        ViewThatFits(in: .horizontal) {
            tools(words: true)
            tools(words: false)
            tools(words: false, short: true)
        }
        .padding(.horizontal, -7)
    }

    private func tools(words: Bool, short: Bool = false) -> some View {
        HStack(spacing: 0) {
            LanguageMenu(languages: catalogue.languages, selected: model.shelf.language ?? Language.any, first: Language.any, short: short) {
                model.shelf.language = $0 == Language.any ? nil : $0
            }
            Menu {
                Picker("Sort", selection: $model.shelf.order) {
                    ForEach(Shelf.Order.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.inline).labelsHidden()
                if let seen = catalogue.models.compactMap({ $0.popularity?.seen }).max() {
                    Divider()
                    Text("Popular: downloads on Hugging Face in 30 days, \(month(seen))")
                }
            } label: {
                Tool(symbol: "arrow.up.arrow.down", title: words ? model.shelf.order.rawValue : nil, opens: true)
            }
            .toolMenu()
            .accessibilityLabel("Sort: \(model.shelf.order.rawValue)")
            Spacer(minLength: 6)
            Menu {
                Picker("Size", selection: $model.shelf.largest) {
                    Text("Any size").tag(Double?.none)
                    ForEach([3.0, 2, 1], id: \.self) { Text("Up to \(Int($0)) GB").tag(Double?.some($0)) }
                }
                .pickerStyle(.inline).labelsHidden()
                Divider()
                Toggle("Commercial use allowed", isOn: $model.shelf.commercial)
                Toggle("Measured by Vocula", isOn: $model.shelf.measured)
            } label: {
                Tool(
                    symbol: "line.3.horizontal.decrease", title: words ? "Filter" : nil, opens: true,
                    color: model.shelf.filters ? Theme.accentText : Theme.ink)
            }
            .toolMenu()
            .accessibilityLabel(model.shelf.filters ? "Filter, on" : "Filter")
        }
    }

    @ViewBuilder private func section(_ title: String, _ listings: [Listing], prominent: Bool = false) -> some View {
        if !listings.isEmpty {
            Text(title).font(.callout.weight(.semibold)).foregroundStyle(Theme.muted)
                .padding(.top, 14).padding(.bottom, 6).padding(.leading, 2)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(listings) { listing in
                    if listing.id != listings.first?.id {
                        Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 12)
                    }
                    row(listing, prominent: prominent)
                }
            }
            .card()
        }
    }

    private func row(_ listing: Listing, prominent: Bool) -> some View {
        let build = catalogue.shown(listing, model.voices)
        let standing = model.standing(build, of: listing, in: catalogue)
        return HStack(spacing: 16) {
            Button { model.open(listing) } label: {
                HStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(listing.name).fontWeight(.semibold)
                            if !listing.commercial { PersonalUse() }
                        }
                        Text(listing.summary).font(.line)
                        Text(standing.text).font(.fact).monospacedDigit().foregroundStyle(Theme.muted)
                        if narrow, !build.busy {
                            Text(build.likeness(in: wanted).map { "Measured by Vocula in \(Language.name($0.language))" } ?? "Not measured yet")
                                .font(.fact).foregroundStyle(Theme.muted)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if !narrow, standing.leavesRoom { likeness(build).frame(width: Self.scale) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(Press())
            .accessibilityHint("Opens its page")
            Group {
                #if os(macOS)
                StandingControl(model: model, build: build, listing: listing, standing: standing, prominent: prominent)
                #else
                StandingSign(build: build, standing: standing)
                #endif
            }
            .frame(minWidth: narrow ? nil : 58, alignment: .trailing)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
    }

    private var wanted: String { model.shelf.language ?? "en" }

    #if os(macOS)
    private static let scale: CGFloat = 132
    private let narrow = false
    #else
    private static let scale: CGFloat = 170
    /// An iPhone has no room for the scale, so a line says what there is.
    private var narrow: Bool { !model.wide }
    #endif

    @ViewBuilder private func likeness(_ build: Build) -> some View {
        if let found = build.likeness(in: wanted) {
            VStack(alignment: .leading, spacing: 7) {
                Text("Like the person, \(Language.name(found.language))").font(.fact).foregroundStyle(Theme.muted)
                LikenessScale(model: model, mark: build.id, finding: found, method: catalogue.methods[found.method])
            }
        } else {
            Unmeasured()
        }
    }
}

extension AppModel {
    /// The size on a model's page: the one picked, or the one its row is about.
    func picked(of listing: Listing, in catalogue: Catalogue) -> Build {
        listing.builds.first { $0.id == size } ?? catalogue.shown(listing, voices)
    }

    fileprivate func standing(_ build: Build, of listing: Listing, in catalogue: Catalogue, sized: Bool = true) -> Standing {
        #if os(macOS)
        return Standing(
            build, of: listing, in: catalogue, voices: voices, online: online, left: left(of: build),
            arrived: arrived.contains(build.id), sized: sized, name: Language.name)
        #else
        return Standing(
            build, of: listing, in: catalogue, voices: standalone ? [] : voices, left: left(of: build), sized: sized, afar: true,
            name: Language.name)
        #endif
    }
}

extension Standing {
    /// A row with a long sentence or a wide button has no room for the scale.
    fileprivate var leavesRoom: Bool { [nil, .get, .stop, .open].contains(act) && symbol == nil }
}

extension Font {
    #if os(macOS)
    /// What a model is for, under its name.
    fileprivate static let line = Font.callout
    /// Sizes, sources and other small print.
    fileprivate static let fact = Font.subheadline
    #else
    fileprivate static let line = Font.subheadline
    fileprivate static let fact = Font.footnote
    #endif
}

/// How far a download is.
struct ProgressRing: View {
    let part: Double

    var body: some View {
        ZStack {
            Circle().stroke(Theme.bubble, lineWidth: 3)
            Circle().trim(from: 0, to: part).stroke(Theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 25, height: 25)
        .animation(.linear(duration: 0.4), value: part)
        .accessibilityLabel("Downloading")
        .accessibilityValue("\(Int(part * 100)) percent")
    }
}

/// What a row ends with while there is nothing to press.
struct StandingSign: View {
    let build: Build
    let standing: Standing

    var body: some View {
        if standing.inUse {
            Text("In use").fontWeight(.semibold).foregroundStyle(Theme.accentText).fixedSize()
        } else if build.state == "downloading" {
            ProgressRing(part: build.part)
        } else if let symbol = standing.symbol ?? (standing.act == .open ? "chevron.right" : nil) {
            Image(systemName: symbol).foregroundStyle(Theme.muted).accessibilityHidden(true)
        }
    }
}

/// "Not measured yet" is a dashed empty box, and never a number.
private struct Unmeasured: View {
    var body: some View {
        Text("Not measured yet").font(.fact).foregroundStyle(Theme.muted)
            .padding(.horizontal, 8).padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .overlay {
                RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.orbGrey, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }
    }
}

private struct PersonalUse: View {
    var body: some View {
        Text("Not for commercial use").font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(Theme.bubble, in: Capsule())
    }
}

/// How close a clone is, between what other people and what two recordings of one person score.
/// The mark slides in from the other people, once.
private struct LikenessScale: View {
    let model: AppModel
    /// What the mark is about, to remember that it slid in.
    let mark: String
    let finding: Build.Finding
    let method: Catalogue.Method?
    var words = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let value = min(1, max(0, finding.value ?? 0))
        let others = range(method?.otherPeople), same = range(method?.samePerson)
        let at = still || model.placed.contains(mark) ? value : others.map { ($0.lowerBound + $0.upperBound) / 2 } ?? 0
        VStack(spacing: 4) {
            GeometryReader { space in
                let width = space.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.bubble).frame(height: 8)
                    ForEach([others, same].compactMap { $0 }, id: \.self) { part in
                        Capsule().fill(Theme.muted.opacity(0.5))
                            .frame(width: width * (part.upperBound - part.lowerBound), height: 8)
                            .offset(x: width * part.lowerBound)
                    }
                    Capsule().fill(Theme.accent).frame(width: 4, height: 16).offset(x: (width - 4) * at)
                }
            }
            .frame(height: 16)
            if words, others != nil, same != nil {
                HStack {
                    Text("other people")
                    Spacer(minLength: 8)
                    Text("two recordings of one person")
                }
                .font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .onAppear { withAnimation(still ? nil : Animation.spring(response: 0.9, dampingFraction: 0.8)) { _ = model.placed.insert(mark) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(described(others, same))
    }

    private func range(_ ends: [Double]?) -> ClosedRange<Double>? {
        guard let ends, ends.count == 2, ends[0] <= ends[1] else { return nil }
        return ends[0]...ends[1]
    }

    private func described(_ others: ClosedRange<Double>?, _ same: ClosedRange<Double>?) -> String {
        func said(_ range: ClosedRange<Double>) -> String {
            String(format: "%.2f to %.2f", range.lowerBound, range.upperBound)
        }
        var text = String(format: "Likeness %.2f in ", finding.value ?? 0) + Language.name(finding.language)
        if let others, let same {
            text += ". Two recordings of one person score \(said(same)), two different people \(said(others))"
        }
        return text
    }
}

// MARK: One model

struct ModelPage: View {
    let model: AppModel
    let catalogue: Catalogue
    let listing: Listing
    @Namespace private var sizes

    private var build: Build { model.picked(of: listing, in: catalogue) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {  // Its name is in the header.
                Text(listing.summary)
                if !listing.commercial { PersonalUse() }
            }
            if listing.builds.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(listing.builds) { item in
                            Button("\(item.label), \(gigabytes(item.bytes))") { model.size = item.id }
                                .buttonStyle(Choice(chosen: item.id == build.id, row: sizes))
                                .accessibilityAddTraits(item.id == build.id ? .isSelected : [])
                        }
                    }
                    .padding(1)  // The outline is half outside.
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .animation(Theme.move, value: build.id)
            }
            actions
            #if os(iOS)
            if model.wide {
                sideBySide
            } else {
                VStack(spacing: 12) {  // What was measured comes first, if anything was.
                    if !build.measured.isEmpty { measured }
                    advice
                    others
                    if build.measured.isEmpty { measured }
                    facts
                }
            }
            #else
            sideBySide
            #endif
        }
    }

    private var sideBySide: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
            VStack(spacing: 12) {
                advice
                others
            }
            VStack(spacing: 12) {
                measured
                facts
            }
        }
    }

    // MARK: What to do

    private var actions: some View {
        let standing = model.standing(build, of: listing, in: catalogue, sized: false)
        let speaks = model.voice.map { catalogue.speaker(for: $0)?.id == build.id && !model.modelGone } ?? false
        return VStack(alignment: .leading, spacing: 8) {
            if build.installed, !model.standalone {
                Actions {
                    hear(prominent: !speaks && standing.act != .update)
                    if let voice = model.voice {
                        if speaks {
                            Label("Speaks for \(voice.name)", systemImage: "checkmark.circle.fill")
                                .fontWeight(.semibold).foregroundStyle(Theme.accentText)
                        } else {
                            Button { Task { await model.choose(model: build.id) } } label: {
                                Text("Use it for \(voice.name)").frame(maxWidth: model.buttonWidth)
                            }
                            .buttonStyle(Pill())
                        }
                    }
                }
            }
            #if os(macOS)
            if !build.installed {
                HStack(spacing: 12) {
                    StandingControl(
                        model: model, build: build, listing: listing, standing: standing, prominent: true, large: true)
                    Text(standing.text).monospacedDigit().foregroundStyle(Theme.muted)
                }
            } else if let act = standing.act, ![.hear, .open].contains(act) {
                HStack(spacing: 12) {
                    Text(standing.text).foregroundStyle(Theme.muted)
                    StandingControl(
                        model: model, build: build, listing: listing, standing: standing, prominent: act == .update)
                }
            }
            #else
            if !build.installed {
                HStack(spacing: 12) {
                    Text(standing.text).monospacedDigit().foregroundStyle(Theme.muted)
                    if build.busy { StandingSign(build: build, standing: standing) }
                }
                if !build.busy { Text("Get it in Vocula on your Mac, under **Models**.") }
            }
            #endif
            if let note = model.note { Text(note).foregroundStyle(Theme.muted) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The test sentence: made once, and played again.
    @ViewBuilder private func hear(prominent: Bool) -> some View {
        let clip: Turn? = model.tried?.build == build.id ? model.turns.first { $0.id == model.tried?.clip } : nil
        if let clip, !clip.finished {
            HStack(spacing: 8) {
                ForkMark(size: 24, humming: true).frame(width: 30, height: 30)
                Text(model.stage).foregroundStyle(Theme.muted)
                Button("Stop") { Task { await model.cancel() } }.buttonStyle(Pill(wide: false))
            }
        } else if let clip, clip.file != nil, clip.voiceID == model.voice?.id {
            let playing = clip.playing != nil
            Button { playing ? model.stopPlaying() : model.replay(clip) } label: {
                Label(playing ? "Stop" : "Hear it again", systemImage: playing ? "stop.fill" : "play.fill")
                    .frame(maxWidth: model.buttonWidth)
            }
            .buttonStyle(Pill(prominent: prominent))
        } else {
            Button { model.hear(build, of: listing) } label: {
                Label("Hear it in my voice", systemImage: "play.fill").frame(maxWidth: model.buttonWidth)
            }
            .buttonStyle(Pill(prominent: prominent))
            .disabled(model.generating || model.voice?.ready != true)
            .help(model.voice?.ready == true ? "" : "Make a voice first")
            if let error = clip?.error { Text(error).foregroundStyle(Theme.record) }
        }
    }

    // MARK: What is known about it

    #if os(macOS)
    private let mac = "this Mac"
    #else
    private let mac = "your Mac"
    #endif

    private func title(_ text: String) -> some View {
        Text(text).font(.callout.weight(.semibold)).foregroundStyle(Theme.muted).accessibilityAddTraits(.isHeader)
    }

    private func points(_ texts: [String], symbol: String, color: Color) -> some View {
        ForEach(texts, id: \.self) { text in
            Label { Text(text).frame(maxWidth: .infinity, alignment: .leading) } icon: {
                Image(systemName: symbol).foregroundStyle(color)
            }
        }
    }

    private var advice: some View {
        VStack(alignment: .leading, spacing: 7) {
            title("Good for")
            points(listing.goodFor, symbol: "checkmark", color: Theme.accentText)
            if !listing.notGoodFor.isEmpty {
                title("Not good for").padding(.top, 8)
                points(listing.notGoodFor, symbol: "minus", color: Theme.muted)
            }
        }
        .padding(14).card()
    }

    private func line(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name)
            Spacer(minLength: 8)
            Text(value).monospacedDigit().foregroundStyle(Theme.muted).multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var others: some View {
        if let reported = listing.reported, let first = reported.first {
            VStack(alignment: .leading, spacing: 6) {
                title("Measured by others")
                ForEach(reported, id: \.self) { report in
                    if let text = report.said(Language.name) { line(text.title, text.value) }
                }
                Text("\(first.source) Their scale is not ours, so the two cannot be compared.")
                    .font(.fact).foregroundStyle(Theme.muted)
            }
            .padding(14).card()
        }
    }

    private var measured: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("Measured by Vocula")
            if build.measured.isEmpty {
                Unmeasured()
                Text("Likeness and right words appear here once we have tested it. Until then your own ears are the best test.")
                    .font(.fact).foregroundStyle(Theme.muted)
            }
            ForEach(build.measured, id: \.self) { finding in
                if let name = finding.title {
                    VStack(spacing: 6) {
                        HStack {
                            Text(name).fontWeight(.semibold)
                            Spacer(minLength: 8)
                            Text(finding.said(Language.name)).monospacedDigit().foregroundStyle(Theme.muted)
                        }
                        if finding.metric == "likeness" {
                            LikenessScale(
                                model: model, mark: "\(build.id) \(finding.language)", finding: finding,
                                method: catalogue.methods[finding.method], words: true)
                        }
                    }
                }
            }
            if let source = build.measured.first?.source(Language.name) {
                let missing = Set(model.voices.compactMap(\.language)).filter { code in
                    listing.languages.contains(code) && build.likeness(in: code) == nil
                }
                Text(source + missing.sorted().map { " \(Language.name($0)) is not measured yet." }.joined())
                    .font(.fact).foregroundStyle(Theme.muted)
            }
            if let pace = build.pace {
                line("10 s of speech on \(mac)", String(format: "%.0f s, from your clips", pace * 10))
            } else {
                Text("Its speed on \(mac) appears after your first clips.").font(.fact).foregroundStyle(Theme.muted)
            }
            if build.memoryGb?.mac == nil {
                Text("Nobody has tested how much memory it needs.").font(.fact).foregroundStyle(Theme.muted)
            }
        }
        .padding(14).card()
    }

    private var facts: some View {
        let languages = listing.languages, licence = listing.licence
        let terms = [
            "\(licence.id), \(listing.commercial ? "commercial use allowed" : "for your own use only")",
            licence.conditions, licence.credit.map { "Credit: " + $0 },
        ].compactMap { $0 }
        return VStack(spacing: 0) {
            fact("Languages", languages.count > 3 ? "\(languages.count)" : languages.map(Language.name).joined(separator: ", "))
                .help(languages.map(Language.name).sorted().joined(separator: ", "))
            rule
            fact("Licence", terms.joined(separator: ". "))
            rule
            fact("Made by", "\(listing.maker), \(month(listing.released))")
            rule
            fact("Runs with", "\(build.runtime.uppercased()), chosen by Vocula")
        }
        .card()
    }

    private var rule: some View { Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 12) }

    private func fact(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).foregroundStyle(Theme.muted)
            Spacer(minLength: 8)
            Text(value).multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .accessibilityElement(children: .combine)
    }
}

