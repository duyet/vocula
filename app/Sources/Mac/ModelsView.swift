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
                            ModelsLibrary(model: model, catalogue: catalogue)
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

/// The one thing to do about a build.
struct StandingControl: View {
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
        case .stop: StopRing(part: build.part) { Task { await model.stopModel(build.id) } }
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
        case .open, nil: StandingSign(build: build, standing: standing)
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
            ProgressRing(part: part)
                .overlay { RoundedRectangle(cornerRadius: 2).fill(Theme.accent).frame(width: 9, height: 9) }
                .padding(3)
            .contentShape(Circle())
        }
        .buttonStyle(Press())
        .help("Stop the download")
        .accessibilityLabel("Stop the download")
        .accessibilityValue("\(Int(part * 100)) percent")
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
        return Button {
            model.cleaning?.formSymmetricDifference([row.id])
        } label: {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3)
                    .foregroundStyle(on ? Theme.accentText : Theme.muted)
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.title).fontWeight(.medium)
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
