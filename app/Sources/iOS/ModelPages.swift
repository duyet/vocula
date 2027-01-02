import SwiftUI

/// A page about voice models: in Settings on an iPhone, and beside the voices on an iPad.
struct ModelsScreen: View {
    let model: AppModel
    let page: ModelsPage
    var inMenu = false

    var body: some View {
        content
            .menuPage(title, model: model, done: inMenu)
            .animation(Theme.move, value: model.catalogue?.builds.map(\.state))
            .task(id: model.standalone) { await model.refreshModels() }
            .task(id: model.catalogue?.busy) { await model.watchModels() }
    }

    private var title: String {
        switch page {
        case .list: inMenu ? "Voice models" : "Models"
        case .one(let id): listing(id)?.name ?? ""
        case .compare: "Compare"
        case .downloads: "On your Mac"
        }
    }

    private func listing(_ id: String) -> Listing? { model.catalogue?.models.first { $0.id == id } }

    @ViewBuilder private var content: some View {
        if model.standalone, !model.away {
            column(560, trouble: false) { Alone(model: model) }
        } else if page == .compare {
            VStack(spacing: 0) {
                MacTrouble(model: model)
                CompareView(model: model)
            }
            .onDisappear { model.comparisonHidden() }
        } else if let catalogue = model.catalogue {
            switch page {
            case .one(let id):
                column(780) {
                    if let listing = listing(id) { ModelPage(model: model, catalogue: catalogue, listing: listing) }
                }
            case .downloads: column(620) { Downloads(model: model, catalogue: catalogue) }
            default: column(760) { list(catalogue) }
            }
        } else {
            column(560) { if model.error == nil, !model.unreachable, !model.unpaired, !model.away { ProgressView().padding(.top, 80) } }
        }
    }

    private func column(_ width: CGFloat, trouble: Bool = true, @ViewBuilder _ content: () -> some View) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                if trouble { MacTrouble(model: model).padding(.horizontal, -16).padding(.bottom, 8) }  // It has its own margin.
                content()
            }
            .frame(maxWidth: width)
            .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 28)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func list(_ catalogue: Catalogue) -> some View {
        VStack(spacing: 14) {
            ModelsLibrary(model: model, catalogue: catalogue)
            if !model.standalone, !catalogue.downloads.isEmpty {
                Button { model.push(.downloads) } label: {
                    HStack {
                        Text("Downloads")
                        Spacer(minLength: 8)
                        Text(gigabytes(catalogue.downloads.reduce(0) { $0 + $1.bytes })).monospacedDigit().foregroundStyle(Theme.muted)
                        Image(systemName: "chevron.right").foregroundStyle(Theme.muted).accessibilityHidden(true)
                    }
                    .padding(.horizontal, 12).frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(Press())
                .card()
            }
            if !model.wide, model.offersComparison {
                Button { model.beginComparison() } label: {
                    Label("Compare in my voice", systemImage: "waveform").frame(maxWidth: .infinity)
                }
                .buttonStyle(Pill(prominent: true))
                .padding(.top, 6)
            }
            Text("Models live on your Mac. Get and remove them in Vocula there.")
                .font(.footnote).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
        }
    }
}

/// Why the page is not up to date. The screen with the other banners is behind this one.
private struct MacTrouble: View {
    let model: AppModel

    var body: some View {
        if model.unpaired {
            Banner(text: "Your Mac no longer accepts this \(device).", action: "Pair again", run: model.showMac)
        } else if model.unreachable || model.away {
            Banner(
                text: "Your Mac is not reachable." + (model.catalogue == nil ? "" : " This is what it had last time."),
                action: model.loading ? "Looking…" : "Try again", run: { Task { await model.load() } })
        } else if let error = model.error {
            Banner(
                text: model.catalogue == nil ? "Your Mac did not say which models it has. Is its Vocula up to date? \(error)" : error,
                action: "Try again", run: { Task { await model.refreshModels() } })
        }
    }
}

/// What the Mac downloaded, to look at.
private struct Downloads: View {
    let model: AppModel
    let catalogue: Catalogue

    var body: some View {
        let rows = catalogue.downloads
        VStack(alignment: .leading, spacing: 12) {
            Text("\(gigabytes(rows.reduce(0) { $0 + $1.bytes })) of downloads. Remove them in Vocula on the Mac, in **Models**.")
                .font(.subheadline).foregroundStyle(Theme.muted)
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 12) }
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(row.title).fontWeight(.medium)
                            Text(catalogue.purpose(of: row, ticked: [], voices: model.voices))
                                .font(.footnote).foregroundStyle(Theme.muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text(gigabytes(row.bytes)).monospacedDigit().foregroundStyle(Theme.muted)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .accessibilityElement(children: .combine)
                }
            }
            .card()
            Text("Your voices, recordings and clips stay. You can get a model again at any time.")
                .font(.footnote).foregroundStyle(Theme.muted)
        }
    }
}

/// No model that copies a voice runs on an iPhone or iPad yet, so the page says what it can do, and where the rest is.
private struct Alone: View {
    let model: AppModel

    var body: some View {
        let spoken = Dictionary(grouping: model.voices.filter { $0.language != nil }) { $0.language ?? "" }
        VStack(alignment: .leading, spacing: 14) {
            Text("What this \(device) can do alone").font(.callout.weight(.semibold)).foregroundStyle(Theme.muted)
                .padding(.leading, 2).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                row(true, "Speak with the built-in voice", "In \(BuiltInVoice.languages.count) languages, also without a network.")
                row(true, "Record your voice", "Your recordings stay on this \(device) until you move them to a Mac.")
                if spoken.isEmpty {
                    row(false, "Speak in your own voice", missing)
                }
                ForEach(spoken.keys.sorted { Language.name($0) < Language.name($1) }, id: \.self) { code in
                    row(false, "Speak \(Language.name(code)) as \(listed(spoken[code, default: []].map(\.name)))", missing)
                }
            }
            .card()
            Text("A Mac copies your voice with a model that it keeps, and this \(device) plays what it says. You choose the model here.")
                .foregroundStyle(Theme.muted)
            Button { model.showMac() } label: { Text("Use a Mac").frame(maxWidth: model.buttonWidth) }
                .buttonStyle(Pill(prominent: true))
        }
    }

    private var missing: String { "No model for an \(device) copies a voice yet. A Mac does it." }

    private func row(_ can: Bool, _ title: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: can ? "checkmark" : "minus").fontWeight(.semibold)
                .foregroundStyle(can ? Theme.accentText : Theme.muted).frame(width: 20)
                .accessibilityLabel(can ? "Yes" : "No")
            VStack(alignment: .leading, spacing: 1) {
                Text(title).fontWeight(.medium)
                Text(text).font(.footnote).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }
}
