import SwiftUI

private let releases = URL(string: "https://github.com/duyet/vocula/releases")!

/// The models on this Mac and those one can get: the list, or the page of one of them.
struct ModelsView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            if model.comparison != nil {
                CompareView(model: model)
            } else if let catalogue = model.catalogue {
                let open = catalogue.models.first { $0.id == model.listing }
                ScrollView {
                    Group {
                        if let open {
                            ModelPage(model: model, catalogue: catalogue, listing: open).id(open.id)
                        } else {
                            library(catalogue)
                        }
                    }
                    .frame(maxWidth: 660)
                    .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 28)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                if open == nil, !catalogue.downloads.isEmpty { foot(catalogue) }
            } else {
                Spacer()
                if model.error == nil { ProgressView().controlSize(.small) }
                Spacer()
            }
        }
        .animation(Theme.move, value: model.listing)
        .animation(Theme.move, value: model.catalogue?.builds.map(\.state))
        .task { await model.refreshModels() }
        .task { await model.watchNetwork() }
        .task(id: model.catalogue?.busy) { await model.watchModels() }
        .sheet(isPresented: Binding(get: { model.cleaning != nil }, set: { if !$0 { model.cleaning = nil } })) {
            CleanUp(model: model)
        }
        .alert(
            "Remove \(build(model.removal)?.name ?? "this model")?",
            isPresented: Binding(get: { model.removal != nil }, set: { if !$0 { model.removal = nil } }),
            presenting: model.removal
        ) { id in
            Button("Remove", role: .destructive) { Task { await model.removeModel(id) } }
            Button("Cancel", role: .cancel) {}
        } message: { id in
            Text(removalText(id))
        }
    }

    private func build(_ id: String?) -> Build? { id.flatMap { model.catalogue?.build($0) } }

    private func removalText(_ id: String) -> String {
        guard let catalogue = model.catalogue, let row = catalogue.downloads.first(where: { $0.model == id && $0.kind == "model" })
        else { return "" }
        return catalogue.purpose(of: row, ticked: [row.id], voices: model.voices)
            + ". \(gigabytes(row.frees)) become free. Your voices, recordings and clips stay."
    }

    // MARK: The list

    private func library(_ catalogue: Catalogue) -> some View {
        let shown = model.shelf.sorted(catalogue.models.filter(model.shelf.shows))
        let here = shown.filter { $0.builds.contains { $0.installed || $0.busy } }
        let first = catalogue.speakers.isEmpty && !catalogue.busy
            ? shown.first { $0.builds.contains { $0.default == true } } : nil
        let more = shown.filter { listing in !here.contains { $0.id == listing.id } && listing.id != first?.id }
        let hidden = catalogue.models.count - shown.count
        return VStack(alignment: .leading, spacing: 0) {
            tools(catalogue)
            if model.modelGone, let voice = model.voice, let now = catalogue.speaker(for: voice) {
                Text("The model chosen for \(voice.name) is not available any more. \(now.name ?? now.label) speaks for it.")
                    .foregroundStyle(Theme.muted).padding(.top, 10)
            }
            if let first { section("Your voice needs a model", [first], catalogue, prominent: true) }
            section("On this Mac", here, catalogue)
            section("More models", more, catalogue)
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
                Text("You can go on speaking meanwhile. The square stops the download.")
                    .font(.subheadline).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity).padding(.top, 14)
            }
        }
    }

    private func tools(_ catalogue: Catalogue) -> some View {
        HStack(spacing: 0) {
            LanguageMenu(languages: catalogue.languages, selected: model.shelf.language ?? Language.any, first: Language.any) {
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
                Tool(symbol: "arrow.up.arrow.down", title: model.shelf.order.rawValue, opens: true)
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
                    symbol: "line.3.horizontal.decrease", title: "Filter", opens: true,
                    color: model.shelf.filters ? Theme.accentText : Theme.ink)
            }
            .toolMenu()
            .accessibilityLabel(model.shelf.filters ? "Filter, on" : "Filter")
        }
        .padding(.horizontal, -7)
    }

    @ViewBuilder private func section(
        _ title: String, _ listings: [Listing], _ catalogue: Catalogue, prominent: Bool = false
    ) -> some View {
        if !listings.isEmpty {
            Text(title).font(.callout.weight(.semibold)).foregroundStyle(Theme.muted)
                .padding(.top, 14).padding(.bottom, 6).padding(.leading, 2)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(listings) { listing in
                    if listing.id != listings.first?.id {
                        Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 12)
                    }
                    row(listing, catalogue, prominent: prominent)
                }
            }
            .card()
        }
    }

    private func row(_ listing: Listing, _ catalogue: Catalogue, prominent: Bool) -> some View {
        let build = catalogue.shown(listing, model.voices)
        let standing = model.standing(build, of: listing, in: catalogue)
        return HStack(spacing: 16) {
            Button { model.listing = listing.id } label: {
                HStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(listing.name).fontWeight(.semibold)
                            if !listing.commercial { PersonalUse() }
                        }
                        Text(listing.summary).font(.callout)
                        Text(standing.text).font(.subheadline).monospacedDigit().foregroundStyle(Theme.muted)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if standing.leavesRoom { likeness(build, catalogue).frame(width: 132) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(Press())
            .accessibilityHint("Opens its page")
            StandingControl(model: model, build: build, listing: listing, standing: standing, prominent: prominent)
                .frame(minWidth: 58, alignment: .trailing)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
    }

    @ViewBuilder private func likeness(_ build: Build, _ catalogue: Catalogue) -> some View {
        if let found = build.likeness(in: model.shelf.language ?? "en") {
            VStack(alignment: .leading, spacing: 7) {
                Text("Like the person, \(Language.name(found.language))").font(.subheadline).foregroundStyle(Theme.muted)
                LikenessScale(model: model, mark: build.id, finding: found, method: catalogue.methods[found.method])
            }
        } else {
            Unmeasured()
        }
    }

    private func foot(_ catalogue: Catalogue) -> some View {
        HStack(spacing: 12) {
            let count = catalogue.downloads.count
            Text("\(count) download\(count == 1 ? "" : "s"), \(gigabytes(catalogue.downloads.reduce(0) { $0 + $1.bytes }))")
                .monospacedDigit().foregroundStyle(Theme.muted)
            if let freed = model.freed {
                Text("\(gigabytes(freed)) \(freed == 1e9 ? "is" : "are") free again").monospacedDigit().transition(.opacity)
            }
            Spacer(minLength: 0)
            Button("Clean up") { model.beginCleanUp() }.buttonStyle(Pill())
        }
        .padding(.horizontal, 20)
        .frame(minHeight: 52)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
        .animation(Theme.move, value: model.freed)
    }
}

/// The header of the page: its title, or the way back to the list.
struct ModelsHeader: View {
    let model: AppModel

    var body: some View {
        let listing = model.catalogue?.models.first { $0.id == model.listing }
        HStack(spacing: 6) {
            if listing != nil || model.comparison != nil {
                IconButton(symbol: "chevron.left", label: "Back to Models") {
                    model.listing = nil
                    model.endComparison()
                }
                .padding(.leading, -8)
            }
            Text(model.comparison != nil ? "Compare" : listing?.name ?? "Models").font(.title3.weight(.semibold)).lineLimit(1)
            Spacer()
            if let catalogue = model.catalogue, let listing {
                let build = model.picked(of: listing, in: catalogue)
                if build.installed, catalogue.voices(of: build.id, among: model.voices).isEmpty {
                    Button("Remove") { model.removal = build.id }.buttonStyle(Pill())
                }
            } else if model.comparison == nil, model.offersComparison {
                Button("Compare in my voice", systemImage: "waveform") { model.beginComparison() }
                    .buttonStyle(Pill(prominent: true))
            }
        }
    }
}

extension AppModel {
    /// The size on a model's page: the one picked, or the one its row is about.
    fileprivate func picked(of listing: Listing, in catalogue: Catalogue) -> Build {
        listing.builds.first { $0.id == size } ?? catalogue.shown(listing, voices)
    }

    fileprivate func standing(_ build: Build, of listing: Listing, in catalogue: Catalogue, sized: Bool = true) -> Standing {
        Standing(
            build, of: listing, in: catalogue, voices: voices, online: online, left: left(of: build),
            arrived: arrived.contains(build.id), sized: sized, name: Language.name)
    }
}

extension Standing {
    /// A row with a long sentence or a wide button has no room for the scale.
    fileprivate var leavesRoom: Bool { [nil, .get, .stop, .open].contains(act) && symbol == nil }
}

/// The one thing to do about a build.
private struct StandingControl: View {
    let model: AppModel
    let build: Build
    let listing: Listing
    let standing: Standing
    var prominent = false
    /// On its own page, where the button says the size.
    var large = false

    var body: some View {
        let name = build.name ?? listing.name
        switch standing.act {
        case .get: button(large ? "Get, \(gigabytes(build.left))" : "Get", "Get \(name)") { await model.getModel(build.id) }
        case .retry: button("Try again", "Try again to get \(name)") { await model.getModel(build.id) }
        case .update: button("Update", "Update \(name)") { await model.getModel(build.id) }
        case .stop: StopRing(part: build.done / max(build.bytes, 1)) { Task { await model.stopModel(build.id) } }
        case .remove: button("Remove", "Remove \(name)") { model.removal = build.id }
        case .clean: button("Clean up", "Clean up, to make room") { model.beginCleanUp() }
        case .upgrade: button("Update Vocula", "Update Vocula") { NSWorkspace.shared.open(releases) }
        case .hear:
            Button("Hear it in my voice", systemImage: "play.fill") {
                model.listing = listing.id
                model.hear(build, of: listing)
            }
            .buttonStyle(Pill(prominent: prominent))
            .disabled(model.generating || model.voice?.ready != true)
        case .open:
            Image(systemName: "chevron.right").foregroundStyle(Theme.muted).accessibilityHidden(true)
        case nil:
            if standing.inUse {
                Text("In use").fontWeight(.semibold).foregroundStyle(Theme.accentText).fixedSize()
            } else if let symbol = standing.symbol {
                Image(systemName: symbol).foregroundStyle(Theme.muted).accessibilityHidden(true)
            }
        }
    }

    private func button(_ title: String, _ label: String, run: @escaping () async -> Void) -> some View {
        Button(title) { Task { await run() } }
            .buttonStyle(Pill(prominent: prominent)).fixedSize()
            .accessibilityLabel(label)
    }
}

/// A download is a ring that fills. The square in it stops it.
private struct StopRing: View {
    let part: Double
    let stop: () -> Void

    var body: some View {
        Button(action: stop) {
            ZStack {
                Circle().stroke(Theme.bubble, lineWidth: 3)
                Circle().trim(from: 0, to: part).stroke(Theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                RoundedRectangle(cornerRadius: 2).fill(Theme.accent).frame(width: 9, height: 9)
            }
            .frame(width: 25, height: 25)
            .padding(3)
            .contentShape(Circle())
        }
        .buttonStyle(Press())
        .animation(.linear(duration: 0.4), value: part)
        .help("Stop the download")
        .accessibilityLabel("Stop the download")
        .accessibilityValue("\(Int(part * 100)) percent")
    }
}

/// "Not measured yet" is a dashed empty box, and never a number.
private struct Unmeasured: View {
    var body: some View {
        Text("Not measured yet").font(.subheadline).foregroundStyle(Theme.muted)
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

private struct ModelPage: View {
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
                HStack(spacing: 6) {
                    ForEach(listing.builds) { item in
                        Button("\(item.label), \(gigabytes(item.bytes))") { model.size = item.id }
                            .buttonStyle(Choice(chosen: item.id == build.id, row: sizes))
                            .accessibilityAddTraits(item.id == build.id ? .isSelected : [])
                    }
                }
                .animation(Theme.move, value: build.id)
            }
            actions
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
                VStack(spacing: 12) {
                    advice
                    if let reported = listing.reported, !reported.isEmpty { others(reported) }
                }
                VStack(spacing: 12) {
                    measured
                    facts
                }
            }
        }
    }

    // MARK: What to do

    private var actions: some View {
        let standing = model.standing(build, of: listing, in: catalogue, sized: false)
        let speaks = model.voice.map { catalogue.speaker(for: $0)?.id == build.id && !model.modelGone } ?? false
        return VStack(alignment: .leading, spacing: 8) {
            if build.installed {
                HStack(spacing: 8) {
                    hear(prominent: !speaks && standing.act != .update)
                    if let voice = model.voice {
                        if speaks {
                            Label("Speaks for \(voice.name)", systemImage: "checkmark.circle.fill")
                                .fontWeight(.semibold).foregroundStyle(Theme.accentText)
                        } else {
                            Button("Use it for \(voice.name)") { Task { await model.choose(model: build.id) } }.buttonStyle(Pill())
                        }
                    }
                }
                if let act = standing.act, ![.hear, .open].contains(act) {
                    HStack(spacing: 12) {
                        Text(standing.text).foregroundStyle(Theme.muted)
                        StandingControl(
                            model: model, build: build, listing: listing, standing: standing, prominent: act == .update)
                    }
                }
            } else {
                HStack(spacing: 12) {
                    StandingControl(
                        model: model, build: build, listing: listing, standing: standing, prominent: true, large: true)
                    Text(standing.text).monospacedDigit().foregroundStyle(Theme.muted)
                }
            }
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
                Button("Stop") { Task { await model.cancel() } }.buttonStyle(Pill())
            }
        } else if let clip, clip.file != nil, clip.voiceID == model.voice?.id {
            let playing = clip.playing != nil
            Button(playing ? "Stop" : "Hear it again", systemImage: playing ? "stop.fill" : "play.fill") {
                playing ? model.stopPlaying() : model.replay(clip)
            }
            .buttonStyle(Pill(prominent: prominent))
        } else {
            Button("Hear it in my voice", systemImage: "play.fill") { model.hear(build, of: listing) }
                .buttonStyle(Pill(prominent: prominent))
                .disabled(model.generating || model.voice?.ready != true)
                .help(model.voice?.ready == true ? "" : "Make a voice first")
            if let error = clip?.error { Text(error).foregroundStyle(Theme.record) }
        }
    }

    // MARK: What is known about it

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

    private func others(_ reported: [Listing.Report]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            title("Measured by others")
            ForEach(reported, id: \.self) { report in
                if let text = report.said(Language.name) { line(text.title, text.value) }
            }
            Text("\(reported[0].source) Their scale is not ours, so the two cannot be compared.")
                .font(.subheadline).foregroundStyle(Theme.muted)
        }
        .padding(14).card()
    }

    private var measured: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("Measured by Vocula")
            if build.measured.isEmpty {
                Unmeasured()
                Text("Likeness and right words appear here once we have tested it. Until then your own ears are the best test.")
                    .font(.subheadline).foregroundStyle(Theme.muted)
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
                    .font(.subheadline).foregroundStyle(Theme.muted)
            }
            if let pace = build.pace {
                line("10 s of speech on this Mac", String(format: "%.0f s, from your clips", pace * 10))
            } else {
                Text("Its speed on this Mac appears after your first clips.").font(.subheadline).foregroundStyle(Theme.muted)
            }
            if build.memoryGb?.mac == nil {
                Text("Nobody has tested how much memory it needs.").font(.subheadline).foregroundStyle(Theme.muted)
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

// MARK: Clean-up

/// Everything that was downloaded. What nobody misses is ticked.
private struct CleanUp: View {
    let model: AppModel

    var body: some View {
        let ticked = model.cleaning ?? [], catalogue = model.catalogue
        let frees = catalogue?.freed(ticked) ?? 0, rows = catalogue?.downloads ?? []
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Clean up").font(.title2.weight(.semibold))
                Text("Remove downloads you do not need. \(Int((catalogue?.free ?? 0) / 1e9)) GB are free on this Mac.")
                    .foregroundStyle(Theme.muted)
            }
            if rows.count > 7 {
                ScrollView { list(rows, ticked).padding(1) }.frame(height: 360)  // The outline is half outside.
            } else {
                list(rows, ticked)
            }
            Text("Your voices, recordings and clips stay. You can get a model again at any time.")
                .font(.subheadline).foregroundStyle(Theme.muted)
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel") { model.cleaning = nil }.buttonStyle(Pill()).keyboardShortcut(.cancelAction)
                Button(ticked.isEmpty ? "Nothing to free" : model.removing ? "Removing…" : "Free \(gigabytes(frees))") {
                    Task { await model.cleanUp() }
                }
                .buttonStyle(Pill(prominent: true)).monospacedDigit()
                .disabled(ticked.isEmpty || model.removing)
            }
        }
        .padding(20)
        .frame(width: 440)
        .foregroundStyle(Theme.ink)
        .tint(Theme.accent)
        .background(Theme.background)
    }

    private func list(_ rows: [Stored], _ ticked: Set<String>) -> some View {
        VStack(spacing: 0) {
            ForEach(rows) { item in
                if item.id != rows.first?.id { Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 12) }
                row(item, ticked)
            }
        }
        .card()
    }

    private func row(_ row: Stored, _ ticked: Set<String>) -> some View {
        let on = ticked.contains(row.id)
        let title = row.kind == "unfinished" ? "Unfinished download" : row.kind == "old" ? "Older version" : row.name
        return Button {
            model.cleaning?.formSymmetricDifference([row.id])
        } label: {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3)
                    .foregroundStyle(on ? Theme.accentText : Theme.muted)
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).fontWeight(.medium)
                    if on, let reason = model.leftovers[row.model] {
                        Text(reason).font(.subheadline).foregroundStyle(Theme.record)
                    } else {
                        Text(model.catalogue?.purpose(of: row, ticked: ticked, voices: model.voices) ?? "")
                            .font(.subheadline).foregroundStyle(Theme.muted)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)  // A sheet cuts off a second line otherwise.
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(gigabytes(row.bytes)).monospacedDigit().foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .disabled(model.removing)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
