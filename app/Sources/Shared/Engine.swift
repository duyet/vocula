import Foundation

/// The measures are absent from a recording made on an iPhone alone, which nobody has checked.
struct Quality: Codable {
    let seconds: Double
    let issue: String?
    var levelDb: Double?
    var snrDb: Double?
    var clipped: Double?
}
/// `source` names the file an uploaded take was cut from.
struct Take: Codable, Identifiable { let id: String; let transcript: String; let language: String; let path: String; let quality: Quality; var source: String?
    /// When it was recorded, in seconds since 1970. Absent from an engine older than the app.
    var created: Double? }
struct Voice: Codable, Identifiable {
    let id: String
    let name: String
    let takes: [Take]
    let cleanSeconds: Double
    let ready: Bool
    let reference: [String: [String]]
    /// Under `min` the voice sounds much less like itself; past `best` the model uses no more.
    /// Absent from an engine older than the app.
    var minSeconds: Double?
    var bestSeconds: Double?
    /// The model chosen for it. Without one, the engine's default speaks.
    var model: String?
}
struct Model: Decodable, Identifiable {
    let id: String
    let label: String
    let languages: String
    let codes: [String]?  // Absent from an engine older than the app.
    let styles: Bool
    let `default`: Bool
}
struct Progress: Decodable { let stage: String; let done: Int?; let total: Int? }
struct Health: Decodable { let loaded: String?; let busy: Int; let progress: Progress? }
/// What the engine heard. `busy` means it is generating speech and cannot listen yet.
struct Transcript: Decodable { let text: String; let language: String?; let busy: Bool }
/// What became of an uploaded file. `words` is false when there was no speech model to write them down.
struct Upload: Decodable {
    struct LeftOut: Decodable { let reason: String; let count: Int }
    let added: Int
    let leftOut: [LeftOut]
    let words: Bool
}
/// The speech-to-text model on the Mac: "ready", "missing", "downloading" or "failed".
struct SpeechModel: Decodable { let state: String; let gb: Double; let error: String? }
/// Whether an iPhone may connect, and the link that pairs one.
struct Sharing: Decodable { let enabled: Bool; let link: String? }
/// One line of the streamed /speak answer: "audio", "done" or "error".
struct SpeechEvent: Decodable {
    let event: String
    let index: Int?
    let total: Int?
    let text: String?
    let path: String?
    let duration: Double?
    let error: String?
    /// Said with a clip that another model than the chosen one had to make.
    var note: String?
    /// Where each word starts. Only the voice built into a device tells.
    var marks: [Mark]?
    /// Seconds of work on a clip that is compared, without the wait for its model.
    var took: Double?

    var last: Bool { ["done", "error"].contains(event) }
}

struct EngineError: LocalizedError {
    let errorDescription: String?
    let unpaired: Bool
    /// The engine has no such request yet.
    let older: Bool
    init(_ message: String, unpaired: Bool = false, older: Bool = false) {
        errorDescription = message
        self.unpaired = unpaired
        self.older = older
    }
}

/// Client for the Python service: on this Mac, which it starts when needed, or on the paired Mac.
/// An iPhone without a Mac has none, and `standalone` answers instead.
struct Engine {
    private static let environment = ProcessInfo.processInfo.environment
    static let port = environment["VOCULA_PORT"] ?? "47821"
    static var home: URL {
        #if os(macOS)
        if let granted = DataFolder.granted { return granted }
        #endif
        return usualHome
    }
    private static let usualHome: URL = environment["VOCULA_HOME"].map { URL(fileURLWithPath: $0) }
        ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Vocula")

    /// The Mac this iPhone is paired with. Always nil on the Mac itself.
    let pairing: Pairing?
    private let session: URLSession
    /// Set when the iPhone app works without a Mac.
    let standalone: Standalone?

    init(pairing: Pairing? = nil, standalone: Standalone? = nil) {
        self.pairing = pairing
        self.standalone = standalone
        session = pairing.map {
            URLSession(configuration: .ephemeral, delegate: PinnedCertificate($0.cert), delegateQueue: nil)
        } ?? .shared
    }

    #if os(iOS)
    /// The paired Mac, or this device on its own.
    @MainActor static func current(_ pairing: Pairing?) -> Engine {
        Engine(pairing: pairing, standalone: pairing == nil ? Standalone() : nil)
    }
    #endif

    func close() {
        if pairing != nil { session.invalidateAndCancel() }
    }

    #if os(macOS)
    /// The `engine` folder of a checkout. A local build writes it into Info.plist.
    static var folder: String {
        UserDefaults.standard.string(forKey: "engine")
            ?? Bundle.main.object(forInfoDictionaryKey: "VoculaEngine") as? String
            ?? NSString(string: "~/project/vocula/engine").expandingTildeInPath
    }

    /// One of the engine's programs: from a checkout, or from `uv tool install` for a downloaded app.
    static func program(_ name: String) -> String? {
        ["\(folder)/.venv/bin/\(name)", NSString(string: "~/.local/bin/\(name)").expandingTildeInPath]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static let installCommand =
        "uv tool install --python 3.12 \"git+https://github.com/duyet/vocula#subdirectory=engine\""

    /// What the person runs when the sandbox keeps the app from starting the engine.
    static let startCommand = "~/.local/bin/vocula-service"

    static var mcpCommand: String {
        if DataFolder.sandboxed {  // It cannot look for the program, so assume a release install.
            return "claude mcp add --scope user vocula -- '\(DataFolder.userHome)/.local/bin/vocula-mcp'"
        }
        return "claude mcp add --scope user vocula -- '\(program("vocula-mcp") ?? "\(folder)/.venv/bin/vocula-mcp")'"
    }
    #endif

    func start() async throws {
        if standalone != nil { return }
        #if os(macOS)
        if (try? await health()) != nil { return }
        if DataFolder.sandboxed {
            throw EngineError("The engine is not running. In Terminal, run: \(Self.startCommand)")
        }
        guard let executable = Self.program("vocula-service").map(URL.init(fileURLWithPath:)) else {
            throw EngineError("The engine is not installed. In Terminal, run: \(Self.installCommand)")
        }
        try FileManager.default.createDirectory(at: Self.home, withIntermediateDirectories: true)
        let log = Self.home.appendingPathComponent("service.log")
        if !FileManager.default.fileExists(atPath: log.path) {
            FileManager.default.createFile(atPath: log.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: log)
        try handle.seekToEnd()
        let process = Process()
        process.executableURL = executable
        process.standardOutput = handle
        process.standardError = handle
        try process.run()
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(200))
            if (try? await health()) != nil { return }
        }
        throw EngineError("The engine did not start. See \(log.path).")
        #else
        _ = try await health()  // The Mac runs the engine; all the phone can do is reach it.
        #endif
    }

    #if os(macOS)
    /// What is missing before a sandboxed app can work; nil when nothing is, or outside the sandbox.
    func missingSetup() async -> Setup? {
        guard DataFolder.sandboxed else { return nil }
        let folder = DataFolder.open()
        do {
            _ = try await health()
            return nil
        } catch is URLError {
            return Setup(running: false, folder: folder, problem: DataFolder.problem)
        } catch {
            // It answered, but refused the token, or there was none to send.
            let other = "The running engine uses another data folder. Choose that one."
            return Setup(running: true, folder: false, problem: folder ? other : DataFolder.problem)
        }
    }
    #endif

    func health() async throws -> Health {
        if standalone != nil { return Health(loaded: nil, busy: 0, progress: nil) }
        return try await send("GET", "/health", timeout: 10)
    }

    func voices() async throws -> [Voice] {
        if let standalone { return try await standalone.voices() }
        return try await send("GET", "/voices")
    }

    func models() async throws -> [Model] {
        if standalone != nil { return [] }
        return try await send("GET", "/models")
    }

    /// All there is to get, and what is here. `fresh` looks for a newer list first, which only the Mac may do.
    func catalogue(fresh: Bool = false) async throws -> Catalogue {
        try await send(fresh ? "POST" : "GET", "/catalogue")
    }

    #if os(macOS)
    /// What the removal gave back, and why some of it stayed.
    struct Removal: Decodable { let freed: Double; let error: String? }

    /// Get a model, or its newer version.
    func getModel(_ id: String) async throws -> Catalogue { try await send("POST", "/models/\(id)") }
    func stopModel(_ id: String) async throws -> Catalogue { try await send("POST", "/models/\(id)/stop") }

    /// Delete a model's files, or only those of one `Stored.kind`.
    func removeModel(_ id: String, kind: String? = nil) async throws -> Removal {
        try await send("DELETE", "/models/\(id)", query: kind.map { ["kind": $0] } ?? [:], timeout: 120)
    }
    #endif

    func sharing() async throws -> Sharing { try await send("GET", "/share") }

    func setSharing(_ enabled: Bool) async throws -> Sharing {
        try await send("POST", "/share", body: json(["enabled": enabled]))
    }

    func createVoice(name: String) async throws -> Voice {
        if let standalone { return try await standalone.createVoice(name: name) }
        return try await send("POST", "/voices", body: json(["name": name, "consent": true]))
    }

    func deleteVoice(_ id: String) async throws {
        if let standalone { return try await standalone.deleteVoice(id) }
        let _: Empty = try await send("DELETE", "/voices/\(id)")
    }

    func setModel(voice: String, model: String) async throws -> Voice {
        try await send("POST", "/voices/\(voice)/model", body: json(["model": model]))
    }

    func addTake(voice: String, wav: Data, transcript: String, language: String) async throws -> Voice {
        if let standalone { return try await standalone.addTake(voice: voice, wav: wav, transcript: transcript, language: language) }
        return try await send(
            "POST", "/voices/\(voice)/takes", query: ["transcript": transcript, "language": language], body: wav)
    }

    /// A long file is cut into takes by the engine, which writes their words down if it can.
    func upload(voice: String, wav: Data, language: String, name: String) async throws -> Upload {
        if let standalone {
            _ = try await standalone.addTake(voice: voice, wav: wav, transcript: "", language: language, source: name)
            return Upload(added: 1, leftOut: [], words: false)
        }
        return try await send(
            "POST", "/voices/\(voice)/uploads", query: ["language": language, "name": name], body: wav, timeout: 600)
    }

    /// Nil without a Mac: the model runs on its engine.
    func speechModel() async throws -> SpeechModel? {
        if standalone != nil { return nil }
        let found: SpeechModel = try await send("GET", "/stt")
        return found
    }
    func downloadSpeechModel() async throws -> SpeechModel { try await send("POST", "/stt") }

    /// Nil `language` lets the engine detect it among those the voice model speaks.
    func transcribe(wav: Data, language: String?, model: String?) async throws -> Transcript {
        var query: [String: String] = [:]
        query["model"] = model
        query["language"] = language
        return try await send("POST", "/transcribe", query: query, body: wav, timeout: 120)
    }

    func setWords(voice: String, take: String, words: String) async throws -> Voice {
        if let standalone { return try await standalone.setWords(voice: voice, take: take, words: words) }
        return try await send("POST", "/voices/\(voice)/takes/\(take)", query: ["transcript": words])
    }

    func deleteTake(voice: String, take: String) async throws -> Voice {
        if let standalone { return try await standalone.deleteTake(voice: voice, take: take) }
        return try await send("DELETE", "/voices/\(voice)/takes/\(take)")
    }

    private static var cache: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("vocula-audio")
    }

    private static func copy(of path: String) -> URL {
        cache.appendingPathComponent((path as NSString).lastPathComponent)
    }

    /// Forget the clips copied from a Mac.
    static func clearCache() { try? FileManager.default.removeItem(at: cache) }
    static func forget(_ path: String) { try? FileManager.default.removeItem(at: copy(of: path)) }

    /// A file this device can play: the Mac's own path, or a copy fetched from the paired Mac.
    func file(_ path: String) async throws -> URL {
        guard pairing != nil else { return URL(fileURLWithPath: path) }  // Also an iPhone's own files.
        let copy = Self.copy(of: path)
        if FileManager.default.fileExists(atPath: copy.path) { return copy }
        let content = try await data("GET", "/audio", query: ["path": path])
        try FileManager.default.createDirectory(at: Self.cache, withIntermediateDirectories: true)
        try content.write(to: copy, options: .atomic)
        return copy
    }

    /// Speak, handing over each sentence as soon as the engine has made it.
    /// The engine uses the model chosen for the voice, unless `model` names another for this request.
    /// `job` names the request, so it can be stopped, or collected after a dropped connection.
    func speak(
        voice: String, text: String, language: String, style: String, model: String? = nil, job: String,
        onEvent: @MainActor (SpeechEvent) async throws -> Void
    ) async throws {
        if let standalone { return try await standalone.speak(text: text, language: language, job: job, onEvent: onEvent) }
        var wish: [String: Any] = [
            "voice": voice, "text": text, "language": language, "style": style, "stream": true,
        ]
        wish["model"] = model
        try await follow("/speak", wish, job: job, onEvent: onEvent)
    }

    /// Say one text with several models, handing over each clip as soon as it is made.
    func compare(
        voice: String, text: String, language: String, models: [String], job: String,
        onEvent: @MainActor (SpeechEvent) async throws -> Void
    ) async throws {
        let wish: [String: Any] = ["voice": voice, "text": text, "language": language, "models": models]
        try await follow("/compare", wish, job: job, onEvent: onEvent)
    }

    /// Hands over the events of a job until its last one.
    private func follow(
        _ path: String, _ wish: [String: Any], job: String, onEvent: @MainActor (SpeechEvent) async throws -> Void
    ) async throws {
        var request = try self.request("POST", path, timeout: 1800)
        request.httpBody = try json(wish.merging(["job": job]) { _, new in new })
        var accepted = false
        var delivered = 0
        do {
            let (bytes, response) = try await session.bytes(for: request)
            try check(response, Data())
            accepted = true
            for try await line in bytes.lines where !line.isEmpty {
                let event = try JSONDecoder().decode(SpeechEvent.self, from: Data(line.utf8))
                try await onEvent(event)
                delivered += 1
                if event.last { return }
            }
            throw URLError(.networkConnectionLost)
        } catch let error as URLError where accepted && pairing != nil && error.code != .cancelled {
            // The phone was locked or changed network. The Mac carried on, so pick the job up.
            try await resume(job, after: delivered, onEvent: onEvent)
        }
    }

    private struct Job: Decodable { let events: [SpeechEvent] }

    private func resume(
        _ job: String, after delivered: Int, onEvent: @MainActor (SpeechEvent) async throws -> Void
    ) async throws {
        var delivered = delivered
        var failures = 0
        while true {
            try await Task.sleep(for: .seconds(1))
            do {
                let log: Job = try await send("GET", "/jobs/\(job)")
                failures = 0
                for event in log.events.dropFirst(delivered) {
                    try await onEvent(event)
                    delivered += 1
                    if event.last { return }
                }
            } catch let error as URLError where error.code != .cancelled {
                failures += 1
                if failures == 20 { throw error }
            }
        }
    }

    /// Stop one request, leaving anything Claude Code is generating alone.
    func cancel(job: String) async throws {
        if let standalone { return try await standalone.cancel(job: job) }
        let _: Empty = try await send("POST", "/cancel", body: json(["job": job]))
    }

    private struct Empty: Decodable {}
    private struct Failure: Decodable { let error: String }

    private func json(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object)
    }

    private func request(
        _ method: String, _ path: String, query: [String: String] = [:], timeout: TimeInterval
    ) throws -> URLRequest {
        let base = pairing.map { "https://\($0.host):\($0.port)" } ?? "http://127.0.0.1:\(Self.port)"
        guard var components = URLComponents(string: base + path) else { throw EngineError("Bad address.") }
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
            // The service reads "+" as a space, so it has to be escaped.
            components.percentEncodedQuery = components.percentEncodedQuery?
                .replacingOccurrences(of: "+", with: "%2B")
        }
        var request = URLRequest(url: components.url!, timeoutInterval: timeout)
        request.httpMethod = method
        let token = pairing?.token
            ?? (try? String(contentsOf: Self.home.appendingPathComponent("token"), encoding: .utf8)) ?? ""
        request.setValue("Bearer \(token.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        return request
    }

    private func check(_ response: URLResponse, _ data: Data) throws {
        let status = (response as? HTTPURLResponse)?.statusCode
        if status == 200 { return }
        if status == 401, pairing != nil { throw EngineError("This iPhone is no longer paired.", unpaired: true) }
        let message = (try? JSONDecoder().decode(Failure.self, from: data))?.error
        if message == "Unknown request." {  // The engine has no such path yet.
            throw EngineError("The engine on the Mac is older than this app. Update it, then restart the Mac.", older: true)
        }
        throw EngineError(message ?? "The engine refused the request.")
    }

    private func data(
        _ method: String, _ path: String, query: [String: String] = [:],
        body: Data? = nil, timeout: TimeInterval = 60
    ) async throws -> Data {
        var request = try self.request(method, path, query: query, timeout: timeout)
        request.httpBody = body
        let (data, response) = try await session.data(for: request)
        try check(response, data)
        return data
    }

    private func send<T: Decodable>(
        _ method: String, _ path: String, query: [String: String] = [:],
        body: Data? = nil, timeout: TimeInterval = 30
    ) async throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: try await data(method, path, query: query, body: body, timeout: timeout))
    }
}
