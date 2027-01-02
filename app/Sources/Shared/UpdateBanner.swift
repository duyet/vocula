import Observation
import SwiftUI

#if os(macOS)
import AppKit
#else
import StoreKit
import UIKit
#endif

/// What the app has been told about newer versions, and what the person answered. The rules are in Updates.swift.
@MainActor @Observable
final class UpdateWatch {
    private static let lookup = URL(string: "https://itunes.apple.com/lookup?bundleId=net.duyet.vocula")!
    private static let releases = "https://github.com/duyet/vocula/releases/tag/v"

    private let defaults = UserDefaults.standard
    /// Numbers of the app that runs.
    let running = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    /// The newest app: the registry's on a Mac, the App Store's on an iPhone or iPad.
    private(set) var newest: String?
    /// A copy that TestFlight or a store updates by itself says nothing. An iPhone stays silent until the App Store vouches for it.
    private(set) var official = false
    private(set) var dismissed: Set<String> = []
    private var page: URL?
    private var models: [ModelFacts] = []
    private var checking = false
    #if DEBUG
    private var staged: Update?
    #endif

    init() {
        dismissed = Set(defaults.stringArray(forKey: "updates.dismissed") ?? [])
        #if os(macOS)
        official = !DataFolder.sandboxed
        #else
        newest = defaults.string(forKey: "updates.newest")
        page = defaults.string(forKey: "updates.page").flatMap(URL.init(string:))
        #endif
    }

    /// The one thing to say now. `working` is true while something is being made, recorded, read, sent or downloaded.
    func next(working: Bool, voiceLanguages: [String]) -> Update? {
        #if DEBUG
        if let staged { return dismissed.contains(staged.key) ? nil : staged }
        #endif
        var seen: Set<String> = []
        let languages = voiceLanguages.filter { seen.insert($0).inserted }
        return Update.next(UpdateFacts(
            running: running, newest: newest, official: official, working: working, dismissed: dismissed,
            models: Update.newModels(models, languages: languages, dismissed: dismissed)))
    }

    /// For Settings.
    var line: String { versionLine(running: running, newest: newest, official: official) }

    /// "Not now", or the button was pressed: that version is not mentioned again.
    func dismiss(_ update: Update) {
        dismissed.insert(update.key)
        defaults.set(dismissed.sorted(), forKey: "updates.dismissed")
    }

    /// Opens where the person gets the newer app.
    func open(_ version: String) {
        #if os(macOS)
        if let url = URL(string: Self.releases + version) { NSWorkspace.shared.open(url) }
        #else
        if let page { UIApplication.shared.open(page) }
        #endif
    }

    #if os(macOS)
    /// From the registry the engine already has. No request is made for this.
    func learn(_ catalogue: Catalogue) {
        newest = catalogue.app?.mac?.version
        models = catalogue.models.map { listing in
            // Not enough memory, or a newer Vocula, cannot be fixed here. Too little space can.
            let runs = listing.builds.contains { $0.runtime == "mlx" && ["space", nil].contains($0.lack?.what) }
            let installed = listing.builds.contains(where: \.installed)
            return ModelFacts(id: listing.id, name: listing.name, languages: listing.languages, runs: runs, installed: installed)
        }
        // Whatever was there from the start is not new.
        guard !defaults.bool(forKey: "updates.seeded") else { return }
        defaults.set(true, forKey: "updates.seeded")
        for model in models { dismissed.insert(Update.key(model: model.id)) }
        defaults.set(dismissed.sorted(), forKey: "updates.dismissed")
    }
    #else
    /// Asks the App Store for the newest version, at most once a day, and only from a copy the App Store gave.
    /// This is the only request the app makes by itself. A failed or empty answer changes nothing.
    func check() async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        guard let result = try? await AppTransaction.shared, case .verified(let transaction) = result else { return }
        official = transaction.environment == .production
        let asked = defaults.object(forKey: "updates.asked") as? Date
        guard official, due(last: asked, now: Date()) else { return }
        defaults.set(Date(), forKey: "updates.asked")
        var request = URLRequest(url: Self.lookup, timeoutInterval: 10)
        request.httpShouldHandleCookies = false
        request.setValue("en", forHTTPHeaderField: "Accept-Language")  // Else the system adds the person's own languages.
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200, let answer = StoreAnswer.read(data)
        else { return }
        newest = answer.version
        page = answer.page
        defaults.set(answer.version, forKey: "updates.newest")
        defaults.set(answer.page.absoluteString, forKey: "updates.page")
    }
    #endif

    #if DEBUG
    /// Shows a notice for pictures of the app.
    func rehearse(_ update: Update) { staged = update }
    #endif
}

/// One line at the top of the window, when there is something to say.
struct UpdateBanner: View {
    let model: AppModel

    var body: some View {
        if let update = model.notice {
            Banner(
                text: text(update), action: action(update), run: { follow(update) },
                second: ("Not now", { model.updates.dismiss(update) }), symbol: "arrow.down.circle")
        }
    }

    private func text(_ update: Update) -> String {
        switch update {
        case .app(let version):
            #if os(macOS)
            return "Vocula \(version) is out."
            #else
            return "Vocula \(version) is in the App Store."
            #endif
        case .model(let model):
            let language = Locale.current.localizedString(forLanguageCode: model.language) ?? model.language
            return "A new model speaks \(language): \(model.name)."
        }
    }

    private func action(_ update: Update) -> String {
        switch update {
        case .app:
            #if os(macOS)
            return "See what is new"
            #else
            return "Update"
            #endif
        case .model: return "See it"
        }
    }

    private func follow(_ update: Update) {
        model.updates.dismiss(update)
        if case .app(let version) = update { model.updates.open(version) }
        #if os(macOS)
        if case .model(let new) = update { model.openModels(new.id) }
        #endif
    }
}
