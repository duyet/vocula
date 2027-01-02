import Foundation

/// Every model there is, in the registry's words, and what of it is on the Mac.
struct Catalogue: Decodable {
    /// What a number means: two real recordings of one person score `samePerson`, two people `otherPeople`.
    struct Method: Decodable {
        var samePerson: [Double]?
        var otherPeople: [Double]?
    }
    let free: Double
    var methods: [String: Method] = [:]
    let models: [Listing]
    let downloads: [Stored]
    /// The newest released app.
    var app: Release?

    struct Release: Decodable {
        struct Mac: Decodable { let version: String }
        var mac: Mac?
    }
}

/// A model. Its builds are the sizes one can get.
struct Listing: Decodable, Identifiable {
    struct Licence: Decodable { let id: String; let commercial: String; var conditions: String?; var credit: String? }
    struct Popularity: Decodable { let downloads: Int; let seen: String }
    struct Withdrawn: Decodable { let reason: String }
    /// A number somebody else published.
    struct Report: Decodable, Hashable { let metric: String; let language: String; let value: Double; let by: String; let who: String }

    let id: String
    let name: String
    let maker: String
    let released: String
    let summary: String
    let goodFor: [String]
    let notGoodFor: [String]
    let languages: [String]
    let licence: Licence
    var popularity: Popularity?
    var reported: [Report]?
    var withdrawn: Withdrawn?
    let builds: [Build]

    /// An unknown value counts as no.
    var commercial: Bool { ["yes", "conditions"].contains(licence.commercial) }
}

struct Build: Decodable, Identifiable {
    /// A number Vocula measured.
    struct Finding: Decodable, Hashable {
        let metric: String
        let method: String
        let language: String
        var value: Double?
        var from: Double?
        var to: Double?
        var speakers: Int?
        var clips: Int?
        let device: String
        let date: String
    }
    struct Memory: Decodable { var mac: Double? }
    /// Why this Mac cannot get it: "space", "memory" or "vocula", and the engine's sentence about it.
    struct Lack: Decodable { let what: String; let text: String }

    let id: String
    let label: String
    /// "VoxCPM2 8-bit". Absent if this Vocula cannot run it.
    var name: String?
    var `default`: Bool?
    let bytes: Double
    /// "missing", "waiting", "checking", "downloading", "stopped", "failed" or "ready".
    let state: String
    let installed: Bool
    /// What is here is what the registry lists now.
    let newest: Bool
    /// Bytes still to get, and bytes that are here.
    let left: Double
    let done: Double
    var error: String?
    var lack: Lack?
    /// Seconds of work for one second of speech, from the person's own clips.
    var pace: Double?
    var memoryGb: Memory?
    /// It copies a voice only from recordings whose words are known. Absent if this Vocula cannot run it.
    var words: Bool?
    var measured: [Finding] = []
    var runtime = "mlx"

    /// How much of it is here, from 0 to 1.
    var part: Double { done / max(bytes, 1) }

    var busy: Bool { ["waiting", "checking", "downloading"].contains(state) }

    /// How much a clone sounds like the person, by the newest method. Numbers of two languages never compare.
    func likeness(in language: String?) -> Finding? {
        measured.filter { $0.metric == "likeness" && $0.value != nil && (language == nil || $0.language == language) }
            .max { $0.method < $1.method }
    }
}

/// Files that can be removed: a model's, those of a download that is not finished, or an older version's.
struct Stored: Decodable, Identifiable {
    let model: String
    /// "model", "unfinished" or "old".
    let kind: String
    let name: String
    /// It writes down speech, and speaks for no voice.
    let listens: Bool
    let bytes: Double
    /// Less than `bytes` if another program has the same file.
    let frees: Double
    let shared: Bool
    /// Seconds since 1970.
    var used: Double?

    var id: String { "\(model) \(kind)" }
    var title: String { kind == "unfinished" ? "Unfinished download" : kind == "old" ? "Older version" : name }
}

func gigabytes(_ bytes: Double) -> String { String(format: "%.1f GB", bytes / 1e9) }

/// "My voice, Mai and Ba".
func listed(_ names: [String]) -> String {
    names.count < 2 ? names.joined() : names.dropLast().joined(separator: ", ") + " and " + names.last!
}

/// "January 2027" for "2027-01-02".
func month(_ date: String) -> String {
    let parts = date.split(separator: "-").compactMap { Int($0) }
    let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
        "November", "December"]
    guard parts.count == 3, months.indices.contains(parts[1] - 1) else { return date }
    return "\(months[parts[1] - 1]) \(parts[0])"
}

extension Voice {
    /// The language of most of its recordings.
    var language: String? {
        let count = Dictionary(grouping: takes.filter { $0.quality.issue == nil }, by: \.language).mapValues(\.count)
        return count.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
    }
}

extension Catalogue {
    var builds: [Build] { models.flatMap(\.builds) }
    var busy: Bool { builds.contains(where: \.busy) }
    /// What can speak now, in the engine's order.
    var speakers: [Build] { builds.filter(\.installed) }
    var languages: [String] { Array(Set(models.flatMap(\.languages))) }
    var standard: Build? { builds.first { $0.default == true } }

    func build(_ id: String) -> Build? { builds.first { $0.id == id } }

    /// What speaks for a voice: the model chosen for it, or the default if there is none or it is gone.
    func speaker(for voice: Voice) -> Build? {
        builds.first { $0.id == voice.model && $0.name != nil } ?? standard
    }

    func voices(of build: String, among voices: [Voice]) -> [Voice] {
        voices.filter { speaker(for: $0)?.id == build }
    }

    /// The build that a model's row is about: what the person waits for, uses or has, before what they could get.
    func shown(_ listing: Listing, _ voices: [Voice]) -> Build {
        let builds = listing.builds, used = Set(voices.compactMap { speaker(for: $0)?.id })
        return builds.first(where: \.busy) ?? builds.first { $0.installed && used.contains($0.id) }
            ?? builds.first(where: \.installed) ?? builds.first { $0.default == true } ?? builds[0]
    }

    /// What an installed model speaks, for each language that at least two of them do.
    var compared: [String] {
        let spoken = models.flatMap { listing in listing.builds.filter(\.installed).flatMap { _ in listing.languages } }
        return Dictionary(grouping: spoken) { $0 }.filter { $0.value.count > 1 }.map(\.key)
    }

    /// The models that can say something for a voice side by side, its own first, and why the others cannot.
    func contest(for voice: Voice, in language: String) -> (models: [Build], out: [(build: Build, why: String)]) {
        let own = speaker(for: voice)?.id
        let wordless = voice.heard(in: language).contains { $0.transcript.isEmpty }
        var models: [Build] = [], out: [(build: Build, why: String)] = []
        for build in speakers.filter({ $0.id == own }) + speakers.filter({ $0.id != own }) {
            if self.models.first(where: { $0.builds.contains { $0.id == build.id } })?.languages.contains(language) != true {
                out.append((build, "does not speak \(Language.name(language))"))
            } else if wordless, build.words == true {
                out.append((build, "needs the words of your recordings"))
            } else if models.count == 4 {  // As many as the engine takes.
                out.append((build, "would be one too many to keep in mind"))
            } else {
                models.append(build)
            }
        }
        return (models, out)
    }

    /// What an iPhone or iPad shows. Vocula sells clips there, which the licence of some models does not allow.
    /// One that speaks for a voice already was chosen on the Mac, and stays.
    func forSale(_ voices: [Voice]) -> Catalogue {
        Catalogue(
            free: free, methods: methods,
            models: models.filter { listing in
                listing.commercial || listing.builds.contains { !self.voices(of: $0.id, among: voices).isEmpty }
            },
            downloads: downloads)
    }

    // MARK: Clean-up

    /// Nobody misses these. Never what another program may have put here, or may use.
    func unneeded(_ voices: [Voice]) -> Set<String> {
        Set(downloads.filter { row in
            !row.shared && (row.kind != "model"
                || !row.listens && !voices.isEmpty && self.voices(of: row.model, among: voices).isEmpty)
        }.map(\.id))
    }

    /// What a row is for, or what its removal means once it is ticked.
    func purpose(of row: Stored, ticked: Set<String>, voices: [Voice], now: Date = Date()) -> String {
        var text: String
        let names = listed(self.voices(of: row.model, among: voices).map(\.name))
        if row.kind == "unfinished" {
            text = "\(row.name). It goes on where it stopped if you get it again"
        } else if row.kind == "old" {
            text = row.name
        } else if row.listens {
            text = "Writes down what you say"
        } else if names.isEmpty {
            text = "No voice uses it" + (row.used.map { ". Last used " + ago(now.timeIntervalSince1970 - $0) } ?? "")
        } else if !ticked.contains(row.id) {
            text = "Speaks for \(names)"
        } else {
            let gone = Set(downloads.filter { $0.kind == "model" && ticked.contains($0.id) }.map(\.model))
            let others = speakers.filter { !gone.contains($0.id) }
            let next = others.first { $0.default == true } ?? others.first
            text = next.map { "\(names) will use \($0.name ?? $0.label) instead" }
                ?? "You cannot speak in your voice until you get one again"
        }
        if row.shared { text += ". Other apps may use it, so this frees \(gigabytes(row.frees)) of \(gigabytes(row.bytes))" }
        return text
    }

    func freed(_ ticked: Set<String>) -> Double {
        downloads.filter { ticked.contains($0.id) }.reduce(0) { $0 + $1.frees }
    }

    /// The ticked rows of these models that are still here. A model that lost some of its files is an unfinished one.
    func left(of ticked: Set<String>, where failed: (String) -> Bool) -> Set<String> {
        Set(downloads.filter { row in
            failed(row.model) && (ticked.contains(row.id) || row.kind == "unfinished" && ticked.contains("\(row.model) model"))
        }.map(\.id))
    }
}

private func ago(_ seconds: Double) -> String {
    let days = Int(seconds / 86400)
    return days < 1 ? "today" : days == 1 ? "yesterday" : "\(days) days ago"
}

/// The order and the filters of the list.
struct Shelf {
    enum Order: String, CaseIterable {
        case popular = "Popular", newest = "Newest", smallest = "Smallest", measured = "Best measured"
    }
    var language: String?
    var order = Order.popular
    /// In GB.
    var largest: Double?
    var commercial = false
    var measured = false

    var filters: Bool { largest != nil || commercial || measured }

    mutating func clear() { self = Shelf(order: order) }

    func shows(_ listing: Listing) -> Bool {
        (language.map(listing.languages.contains) ?? true)
            && (largest.map { limit in listing.builds.contains { $0.bytes <= limit * 1e9 } } ?? true)
            && (!commercial || listing.commercial)
            && (!measured || listing.builds.contains { !$0.measured.isEmpty })
    }

    func sorted(_ listings: [Listing]) -> [Listing] {
        func rank(_ listing: Listing) -> Double {
            switch order {
            case .popular: return Double(listing.popularity?.downloads ?? -1)
            case .newest: return Double(listing.released.filter(\.isNumber)) ?? 0
            case .smallest: return -(listing.builds.map(\.bytes).min() ?? 0)
            case .measured: return listing.builds.compactMap { $0.likeness(in: language ?? "en")?.value }.max() ?? -1
            }
        }
        return listings.sorted { (rank($1), $0.name) < (rank($0), $1.name) }
    }

    /// "No model speaks Khmer and is under 1 GB"
    func nothing(_ name: (String) -> String) -> String {
        let wishes = [
            language.map { "speaks \(name($0))" }, largest.map { "is under \(Int($0)) GB" },
            commercial ? "allows commercial use" : nil, measured ? "was measured by Vocula" : nil,
        ].compactMap { $0 }
        return "No model " + listed(wishes)
    }
}

/// Where a build stands, in a sentence, and the one thing to do about it.
struct Standing: Equatable {
    enum Act { case get, stop, retry, update, remove, clean, upgrade, hear, open }
    var text: String
    var act: Act?
    /// In place of a button, while there is nothing to do.
    var symbol: String?
    var inUse = false

    /// `left` is the time the download still takes. `arrived`: it came while the person was looking.
    /// `sized` is off where the button says the size. `afar` is an iPhone or iPad: it only looks, and the Mac does the rest.
    init(
        _ build: Build, of listing: Listing, in catalogue: Catalogue, voices: [Voice], online: Bool = true,
        left: String = "", arrived: Bool = false, sized: Bool = true, afar: Bool = false, name: (String) -> String = { $0 }
    ) {
        func say(_ text: String, _ act: Act? = nil, symbol: String? = nil, inUse: Bool = false) -> Standing {
            Standing(text: text, act: act, symbol: symbol, inUse: inUse)
        }
        let size = (listing.builds.count > 1 ? build.label + ", " : "") + gigabytes(build.bytes)
        let part = String(format: "%.1f of ", build.done / 1e9) + gigabytes(build.bytes)
        let speaksFor = listed(catalogue.voices(of: build.id, among: voices).map(\.name))
        self = {
            switch build.state {
            case "waiting": return say("Waits for the other download", .stop)
            case "checking": return say("Checking the files", symbol: "waveform")
            case "downloading": return say(part + (left.isEmpty ? "" : ", " + left), .stop)
            case "failed" where !afar && build.lack?.what != "space": return say(build.error ?? "The download failed.", .retry)
            default: break
            }
            if build.installed {
                if let gone = listing.withdrawn { return say("No longer offered. \(gone.reason) Your copy still works.", .remove) }
                if !build.newest, !afar {
                    if let lack = build.lack { return say("A newer version. \(lack.text) Yours works meanwhile.", .clean) }
                    if online { return say("A newer version, \(gigabytes(build.left)). Yours works until you change.", .update) }
                }
                if arrived { return say("Ready", .hear) }
                return speaksFor.isEmpty ? say(size, .open) : say("\(size). Speaks for \(speaksFor)", inUse: true)
            }
            if let lack = build.lack, lack.what != "space" { return say(lack.text, lack.what == "vocula" ? .upgrade : nil) }
            if !afar {
                if !online { return say("You are offline. Models on this Mac still work.", symbol: "wifi.slash") }
                if let lack = build.lack { return say(lack.text, .clean) }
                if build.state == "stopped" { return say("Stopped at \(part). It goes on from there.", .get) }
            }
            var facts = afar ? [sized ? "\(size), not on your Mac" : "Not on your Mac"] : sized ? [size] : []
            if !listing.commercial { facts.append("For your own use only") }
            for voice in voices {
                guard let spoken = voice.language, !listing.languages.contains(spoken) else { continue }
                facts.append("Does not speak \(name(spoken)), which \(voice.name) uses")
                break
            }
            return say(facts.joined(separator: ". "), .get)
        }()
        if afar { act = build.busy || inUse ? nil : .open }
    }

    private init(text: String, act: Act?, symbol: String?, inUse: Bool) {
        (self.text, self.act, self.symbol, self.inUse) = (text, act, symbol, inUse)
    }
}

/// What others found, in their own words and on their own scale.
extension Listing.Report {
    func said(_ name: (String) -> String) -> (title: String, value: String)? {
        switch metric {
        case "likeness": return ("Likeness, " + name(language), String(format: "%g of 100", value))
        case "word_errors": return ("Wrong words, " + name(language), String(format: "%g in 100", value))
        default: return nil
        }
    }

    var source: String { who == "maker" ? "Says its maker." : "From the \(by)." }
}

/// What the page of a model says about a number.
extension Build.Finding {
    /// "8 of 8 sentences", "15 to 20 s". Nil for what this version does not know.
    var title: String? {
        ["likeness": "Sounds like the person", "word_errors": "Says the right words", "speed": "10 s of speech takes"][metric]
    }

    func said(_ name: (String) -> String) -> String {
        switch metric {
        case "likeness": return String(format: "%.2f, ", value ?? 0) + name(language)
        case "word_errors":
            if value == 0, let clips { return "\(clips) of \(clips) sentences" }
            return String(format: "%g wrong in 100", value ?? 0)
        default:
            let times = [from, to].compactMap { $0 }.map { String(format: "%.0f", $0 * 10) }
            return (times.isEmpty ? String(format: "%.0f", (value ?? 0) * 10) : times.joined(separator: " to ")) + " s"
        }
    }

    /// "January 2027, on Apple M2, 16 GB, with 4 speakers in English"
    func source(_ name: (String) -> String) -> String {
        "\(month(date)), on \(device)" + (speakers.map { ", with \($0) speakers in \(name(language))" } ?? "") + "."
    }
}
