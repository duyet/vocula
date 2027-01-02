import Foundation

/// What Vocula may tell a person once: a newer app, or a new model. The rules are here, with nothing
/// that looks at the network or the screen, so that tests can run them.
enum Update: Equatable {
    case app(String)
    case model(NewModel)

    /// What "Not now" keeps: the notice for this version, or for this model.
    var key: String {
        switch self {
        case .app(let version): return "app \(version)"
        case .model(let model): return Update.key(model: model.id)
        }
    }

    static func key(model id: String) -> String { "model \(id)" }
}

/// A model that speaks `language`, one of the languages of the person's voices.
struct NewModel: Equatable {
    let id: String
    let name: String
    let language: String
}

/// What is known when the app decides whether to speak.
struct UpdateFacts {
    /// The version that runs now.
    var running: String
    /// The newest released version, as the registry or the App Store said. Nil when nobody did.
    var newest: String?
    /// False for a copy that TestFlight or a store updates by itself.
    var official = true
    /// Something is being made, recorded, read, sent or downloaded.
    var working = false
    var dismissed: Set<String> = []
    var models: [NewModel] = []
}

/// A model of the registry, as far as a notice cares.
struct ModelFacts {
    let id: String
    let name: String
    let languages: [String]
    /// This device can run it.
    let runs: Bool
    /// It is on this device already, so there is nothing to get.
    let installed: Bool
}

extension Update {
    /// The one thing to say, or nil. The app comes before a model.
    static func next(_ facts: UpdateFacts) -> Update? {
        guard !facts.working else { return nil }
        if facts.official, let newest = facts.newest, isNewer(newest, than: facts.running),
           !facts.dismissed.contains(Update.app(newest).key) {
            return .app(newest)
        }
        return facts.models.first { !facts.dismissed.contains(Update.model($0).key) }.map(Update.model)
    }

    /// Models that run here, are not here yet, and speak a language of the person's voices, which the person has not been told of.
    /// `languages` is in the order of preference: the first one that fits is named.
    static func newModels(_ models: [ModelFacts], languages: [String], dismissed: Set<String>) -> [NewModel] {
        models.compactMap { model in
            guard model.runs, !model.installed, !dismissed.contains(key(model: model.id)),
                  let language = languages.first(where: model.languages.contains)
            else { return nil }
            return NewModel(id: model.id, name: model.name, language: language)
        }
    }
}

/// "1.2.10" as [1, 2, 10]. Nil for anything else, such as "1.0-beta", "" or "1..2".
func versionNumbers(_ version: String) -> [Int]? {
    let parts = version.split(separator: ".", omittingEmptySubsequences: false)
    let numbers = parts.compactMap { part in part.allSatisfy { $0.isASCII && $0.isNumber } ? Int(part) : nil }
    return !parts.isEmpty && numbers.count == parts.count ? numbers : nil
}

/// Whether `version` is later than `other`. A version that is not plain numbers is never later, or earlier.
func isNewer(_ version: String, than other: String) -> Bool {
    guard var mine = versionNumbers(version), var theirs = versionNumbers(other) else { return false }
    let length = max(mine.count, theirs.count)
    mine += Array(repeating: 0, count: length - mine.count)
    theirs += Array(repeating: 0, count: length - theirs.count)
    return theirs.lexicographicallyPrecedes(mine)
}

/// The newest App Store version, from Apple's public lookup.
struct StoreAnswer: Equatable {
    let version: String
    /// The app's page in the App Store.
    let page: URL

    private struct Reply: Decodable {
        struct Result: Decodable { let version: String; let trackViewUrl: String }
        let results: [Result]
    }

    /// Nil for an answer that is empty, is not what Apple sends, or points anywhere but the App Store.
    static func read(_ data: Data) -> StoreAnswer? {
        guard let result = (try? JSONDecoder().decode(Reply.self, from: data))?.results.first,
              versionNumbers(result.version) != nil,
              let page = URL(string: result.trackViewUrl), page.scheme == "https", page.host == "apps.apple.com"
        else { return nil }
        return StoreAnswer(version: result.version, page: page)
    }
}

/// Whether a day has passed since `last`. A last time that lies ahead of the clock counts as long ago.
func due(last: Date?, now: Date, every: TimeInterval = 24 * 3600) -> Bool {
    guard let last else { return true }
    let age = now.timeIntervalSince(last)
    return age >= every || age < 0
}

/// What Settings says of the version, whatever was said before: whether a newer one exists, when that is known.
func versionLine(running: String, newest: String?, official: Bool) -> String {
    let mine = "Vocula \(running)"
    guard official, let newest, versionNumbers(newest) != nil, versionNumbers(running) != nil else { return mine }
    return isNewer(newest, than: running) ? "\(mine). \(newest) is out." : "\(mine). Up to date."
}
