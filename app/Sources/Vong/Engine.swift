import Foundation

struct Quality: Decodable { let seconds: Double; let score: Int; let issue: String? }
struct Take: Decodable, Identifiable { let id: String; let transcript: String; let language: String; let path: String; let quality: Quality }
struct Voice: Decodable, Identifiable {
    let id: String
    let name: String
    let takes: [Take]
    let cleanSeconds: Double
    let ready: Bool
    let reference: [String: [String]]
}
struct Model: Decodable, Identifiable {
    let id: String
    let label: String
    let languages: String
    let downloadGb: Double
    let tested: Bool
    let styles: Bool
}
struct Progress: Decodable { let stage: String; let done: Int?; let total: Int?; let gb: Double? }
struct Health: Decodable { let loaded: String?; let busy: Int; let progress: Progress? }
/// One line of the streamed /speak answer: "audio", "done" or "error".
struct SpeechEvent: Decodable {
    let event: String
    let index: Int?
    let total: Int?
    let text: String?
    let path: String?
    let duration: Double?
    let error: String?
}

struct EngineError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// Client for the local Python service, which it starts when needed.
struct Engine {
    private static let environment = ProcessInfo.processInfo.environment
    static let port = environment["VONG_PORT"] ?? "47821"
    static let home: URL = environment["VONG_HOME"].map { URL(fileURLWithPath: $0) }
        ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Vong")

    /// The `engine` folder of the checkout. The build script writes it into Info.plist.
    static var folder: String {
        UserDefaults.standard.string(forKey: "engine")
            ?? Bundle.main.object(forInfoDictionaryKey: "VongEngine") as? String
            ?? NSString(string: "~/project/vong/engine").expandingTildeInPath
    }

    static var mcpCommand: String {
        "claude mcp add --scope user vong -- '\(folder)/.venv/bin/vong-mcp'"
    }

    func start() async throws {
        if (try? await health()) != nil { return }
        let executable = URL(fileURLWithPath: "\(Self.folder)/.venv/bin/vong-service")
        guard FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw EngineError("The engine is not installed. Run `uv sync` in \(Self.folder).")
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
    }

    func health() async throws -> Health { try await send("GET", "/health") }
    func voices() async throws -> [Voice] { try await send("GET", "/voices") }
    func models() async throws -> [Model] { try await send("GET", "/models") }

    func createVoice(name: String) async throws -> Voice {
        try await send("POST", "/voices", body: json(["name": name, "consent": true]))
    }

    func deleteVoice(_ id: String) async throws {
        let _: Empty = try await send("DELETE", "/voices/\(id)")
    }

    func addTake(voice: String, wav: Data, transcript: String) async throws -> Voice {
        try await send("POST", "/voices/\(voice)/takes", query: ["transcript": transcript], body: wav)
    }

    func deleteTake(voice: String, take: String) async throws -> Voice {
        try await send("DELETE", "/voices/\(voice)/takes/\(take)")
    }

    /// Speak, handing over each sentence as soon as the engine has made it.
    func speak(
        voice: String, text: String, model: String, style: String,
        onEvent: @MainActor (SpeechEvent) throws -> Void
    ) async throws {
        var request = self.request("POST", "/speak", timeout: 1800)
        request.httpBody = try json(["voice": voice, "text": text, "model": model, "style": style, "stream": true])
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw EngineError("The engine refused the request.")
        }
        let decoder = JSONDecoder()
        for try await line in bytes.lines {
            try await onEvent(decoder.decode(SpeechEvent.self, from: Data(line.utf8)))
        }
    }

    func cancel() async throws {
        let _: Empty = try await send("POST", "/cancel")
    }

    private struct Empty: Decodable {}
    private struct Failure: Decodable { let error: String }

    private func json(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object)
    }

    private func request(_ method: String, _ path: String, timeout: TimeInterval, full: Bool = false) -> URLRequest {
        let address = full ? path : "http://127.0.0.1:\(Self.port)\(path)"
        var request = URLRequest(url: URL(string: address)!, timeoutInterval: timeout)
        request.httpMethod = method
        let token = (try? String(contentsOf: Self.home.appendingPathComponent("token"), encoding: .utf8)) ?? ""
        request.setValue("Bearer \(token.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        return request
    }

    private func send<T: Decodable>(
        _ method: String, _ path: String, query: [String: String] = [:],
        body: Data? = nil, timeout: TimeInterval = 30
    ) async throws -> T {
        var components = URLComponents(string: "http://127.0.0.1:\(Self.port)\(path)")!
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
            // The service reads "+" as a space, so it has to be escaped.
            components.percentEncodedQuery = components.percentEncodedQuery?
                .replacingOccurrences(of: "+", with: "%2B")
        }
        var request = self.request(method, components.string!, timeout: timeout, full: true)
        request.httpBody = body
        let (data, response) = try await URLSession.shared.data(for: request)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw EngineError((try? decoder.decode(Failure.self, from: data))?.error ?? "The engine refused the request.")
        }
        return try decoder.decode(T.self, from: data)
    }
}
